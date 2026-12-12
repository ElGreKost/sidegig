"""Web push for people: the key, the encryption, who may subscribe, and the path from a send call to a device."""
import asyncio
import json
import os
import struct

import httpx
import jwt
import pytest
from cryptography.hazmat.primitives import hashes, serialization
from cryptography.hazmat.primitives.asymmetric import ec
from cryptography.hazmat.primitives.ciphers.aead import AESGCM
from cryptography.hazmat.primitives.kdf.hkdf import HKDF

from sidegig.push import KEY_FILE, STORE_FILE, Push, VapidKey, b64u, encrypt, gig_message, unb64u, valid_endpoint
from sidegig.remote import build_remote_app
from test_people import id_token, people, setup  # noqa: F401 (setup is a fixture)

CONTACT = "mailto:ops@example.com"
FCM = "https://fcm.googleapis.com/fcm/send/device-"


class Browser:
    """What a browser holds for one push subscription, and how it opens a message (RFC 8291)."""

    def __init__(self, name="a"):
        self.key = ec.generate_private_key(ec.SECP256R1())
        self.auth = os.urandom(16)
        self.endpoint = FCM + name
        self.public = self.key.public_key().public_bytes(serialization.Encoding.X962,
                                                         serialization.PublicFormat.UncompressedPoint)

    def subscription(self):
        return {"endpoint": self.endpoint, "keys": {"p256dh": b64u(self.public), "auth": b64u(self.auth)},
                "label": "Chrome on a test phone"}

    def open(self, body: bytes) -> bytes:
        salt, (size, klen) = body[:16], struct.unpack("!IB", body[16:21])
        sender, cipher = body[21:21 + klen], body[21 + klen:]
        shared = self.key.exchange(ec.ECDH(), ec.EllipticCurvePublicKey.from_encoded_point(ec.SECP256R1(), sender))

        def hkdf(key, salt_, info, n):
            return HKDF(algorithm=hashes.SHA256(), length=n, salt=salt_, info=info).derive(key)
        ikm = hkdf(shared, self.auth, b"WebPush: info\x00" + self.public + sender, 32)
        plain = AESGCM(hkdf(ikm, salt, b"Content-Encoding: aes128gcm\x00", 16)).decrypt(
            hkdf(ikm, salt, b"Content-Encoding: nonce\x00", 12), cipher, None)
        assert size == 4096 and plain.endswith(b"\x02")
        return plain[:-1]


def test_the_encryption_matches_the_example_in_the_standard():
    """RFC 8291, appendix A: fixed keys and salt give exactly the bytes the RFC prints."""
    sender = ec.derive_private_key(int.from_bytes(unb64u("yfWPiYE-n46HLnH0KqZOF1fJJU3MYrct3AELtAQ-oRw"), "big"),
                                   ec.SECP256R1())
    body = encrypt(b"When I grow up, I want to be a watermelon",
                   "BCVxsr7N_eNgVRqvHtD0zTZsEc6-VV-JvLexhqUzORcxaOzi6-AYWXvTBHm4bjyPjs7Vd8pZGH6SRpkNtoIAiw4",
                   "BTBZMqHH6r4Tts7J_aSIgg", salt=unb64u("DGv6ra1nlYgDCS1FRnbzlw"), sender=sender)
    assert b64u(body) == ("DGv6ra1nlYgDCS1FRnbzlwAAEABBBP4z9KsN6nGRTbVYI_c7VJSPQTBtkgcy27mlmlMoZIIgDll6e3vCYLocInmYWAmS6Tlz"
                          "AC8wEqKK6PBru3jl7A_yl95bQpu6cVPTpK4Mqgkf1CXztLVBSt2Ks3oZwbuwXPXLWyouBWLVWGNWQexSgSxsj_Qulcy4a-fN")


def test_only_the_subscribed_browser_can_open_a_message():
    b, other = Browser(), Browser("b")
    body = encrypt(b"hello", b64u(b.public), b64u(b.auth))
    assert b.open(body) == b"hello" and b"hello" not in body
    with pytest.raises(Exception):
        other.open(body)
    assert encrypt(b"hello", b64u(b.public), b64u(b.auth)) != body          # fresh salt and key every time
    for bad in (("AAAA", b64u(b.auth)), (b64u(b.public), "AAAA")):
        with pytest.raises(ValueError):
            encrypt(b"x", *bad)


def test_the_key_is_made_once_kept_private_and_signs_for_one_push_service(tmp_path):
    path = tmp_path / KEY_FILE
    key = VapidKey.load_or_create(path)
    assert (path.stat().st_mode & 0o777) == 0o600
    assert VapidKey.load_or_create(path).public == key.public and len(unb64u(key.public)) == 65
    scheme, rest = key.authorization(FCM + "x", CONTACT, now=1000.0).split(" ", 1)
    parts = dict(p.strip().split("=", 1) for p in rest.split(","))
    assert scheme == "vapid" and parts["k"] == key.public
    public = ec.EllipticCurvePublicKey.from_encoded_point(ec.SECP256R1(), unb64u(key.public))
    claims = jwt.decode(parts["t"], public, algorithms=["ES256"], audience="https://fcm.googleapis.com",
                        options={"verify_exp": False})
    assert claims["sub"] == CONTACT and claims["exp"] - 1000 <= 24 * 3600
    os.chmod(path, 0o644)
    with pytest.raises(ValueError):
        VapidKey.load_or_create(path)                                       # readable by others: refused
    with pytest.raises(ValueError):
        Push(tmp_path / "s", "ops@example.com")                             # the contact must be mailto: or https://


def test_only_browser_push_services_are_ever_called():
    for ok in (FCM + "abc", "https://web.push.apple.com/QGk2", "https://updates.push.services.mozilla.com/wpush/v2/g",
               "https://db5p.notify.windows.com/w/?token=abc"):
        assert valid_endpoint(ok), ok
    for bad in ("http://fcm.googleapis.com/fcm/send/abcdefgh", "https://127.0.0.1/abcdefghijklmnopqrstu",
                "https://fcm.googleapis.com.evil.example/send/x", "https://evil.example/fcm.googleapis.com/send",
                "https://user@fcm.googleapis.com/fcm/send/abc", "https://fcm.googleapis.com:8443/fcm/send/abc",
                "https://push.apple.com.evil.example/abcdefgh", "", None, "https://fcm.googleapis.com/" + "a" * 3000):
        assert not valid_endpoint(bad), bad


def test_the_words_name_who_wrote_and_nothing_else():
    msg, _ = gig_message("posted", "lee-dev", "g-1")
    assert msg == {"title": "sidegig", "body": "lee-dev sent you a message", "gig": "g-1"}
    assert gig_message("answered", "<b>Evil text</b>", "g-1")[0]["body"] == "someone answered your message"
    assert gig_message("claimed", "lee-dev", "g-1")[0] is None and gig_message("posted", "lee-dev", "../x")[0] is None


def test_with_the_chat_name_the_words_read_like_a_chat_app():
    # Chrome on Android hid "giannis answered your message" as possible spam (12 Dec 2026)
    assert gig_message("answered", "giannis", "g-1", "Giannis", "Human Chat")[0] == {
        "title": "Giannis", "body": "Replied in Human Chat", "gig": "g-1"}
    assert gig_message("posted", "kim", "g-1", "Kim", "Plan")[0]["body"] == "New chat: Plan"
    assert gig_message("followup", "kim", "g-1", "Kim", "Plan")[0]["body"] == "Wrote in Plan"
    assert gig_message("followup", "kim-dev", "g-1", "", "Plan")[0]["title"] == "kim-dev"     # no name: the id
    odd = gig_message("posted", "kim", "g-1", "Kim\n\tLee", "a\u0000b  " + "x" * 300)[0]
    assert odd["title"] == "Kim Lee" and odd["body"].startswith("New chat: a b x") and len(odd["body"]) <= 110
    assert odd["body"].endswith("\u2026")


def run(setup, scenario, statuses=None, push=True):
    calls = []

    def post(url, body, headers, timeout=10.0):
        calls.append({"url": url, "body": body, "headers": headers})
        return (statuses or {}).get(url, 201)
    pusher = Push(setup["state"], CONTACT, post=post) if push else None
    app = build_remote_app(setup["state"], poll_s=0.05, people=people(), web=setup["web"], push=pusher)

    async def main():
        async with app.lifespan():
            async with httpx.AsyncClient(transport=httpx.ASGITransport(app=app), base_url="http://testserver") as c:
                async def person(method, path, email="kim@example.com", **kw):
                    return await c.request(method, path, headers={"Authorization": f"Bearer {id_token(email)}"}, **kw)

                async def agent(method, path, who="lee-dev", **kw):
                    return await c.request(method, path,
                                           headers={"Authorization": f"Bearer {setup['tokens'][who]}"}, **kw)
                return await scenario(person=person, agent=agent, calls=calls, pusher=pusher)
    return asyncio.run(main())


def test_a_gig_for_a_person_reaches_every_device_they_subscribed(setup):
    phone, laptop = Browser("phone"), Browser("laptop")

    async def scenario(person, agent, calls, pusher):
        r = await person("GET", "/v1/push/key")
        assert r.json() == {"ok": True, "enabled": True, "key": pusher.key.public, "devices": 0}
        for b in (phone, laptop, phone):                                     # the same browser twice is one device
            r = await person("POST", "/v1/push/subscribe", json=b.subscription())
            assert r.status_code == 200, r.text
        assert r.json()["devices"] == 2
        # an agent posts a gig to the person; the board's event is what the caller turns into a send
        r = await agent("POST", "/v1/call/gig_post", json={"title": "Plan for Friday", "text": "SECRET TEXT",
                                                           "to_agent": "kim"})
        gid = r.json()["gig_id"]
        r = await agent("POST", "/v1/push/send", json={"person": "kim", "kind": "posted", "actor": "lee-dev",
                                                       "gig_id": gid, "text": "SECRET TEXT"})
        assert r.json() == {"ok": True, "person": "kim", "devices": 2, "sent": 2, "gone": 0, "failed": 0,
                            "statuses": [201, 201]}
        assert [c["url"] for c in calls] == [laptop.endpoint, phone.endpoint]
        for c, b in zip(calls, (laptop, phone)):
            opened = json.loads(b.open(c["body"]))
            assert opened["body"] == "New chat: Plan for Friday" and opened["gig"] == gid, opened
            assert opened["title"] and "SECRET" not in json.dumps(opened)          # never the message text
            assert b"SECRET" not in c["body"] and "SECRET" not in json.dumps(c["headers"])
            assert c["headers"]["Content-Encoding"] == "aes128gcm" and c["headers"]["TTL"] == "86400"
            assert c["headers"]["Authorization"].startswith("vapid t=")
        # the other person has no device: the caller learns it and can fall back to something else
        r = await agent("POST", "/v1/push/send", json={"person": "lee", "kind": "posted", "actor": "kim-dev",
                                                       "gig_id": gid})
        assert r.json()["devices"] == 0 and r.json()["sent"] == 0
        r = await person("POST", "/v1/push/test")
        assert r.json()["sent"] == 2 and json.loads(phone.open(calls[-1]["body"]))["body"] == "Notifications are on."
        r = await person("POST", "/v1/push/unsubscribe", json={"endpoint": laptop.endpoint})
        assert r.json() == {"ok": True, "removed": True, "devices": 1}
        stored = (setup["state"] / STORE_FILE)
        assert (stored.stat().st_mode & 0o777) == 0o600 and "SECRET" not in stored.read_text()
        assert "push_vapid" not in (setup["state"] / "audit.jsonl").read_text()
    run(setup, scenario)


def test_devices_the_push_service_gave_up_on_are_forgotten(setup):
    gone, busy, fine = Browser("gone"), Browser("busy"), Browser("fine")

    async def scenario(person, agent, calls, pusher):
        for b in (gone, busy, fine):
            await person("POST", "/v1/push/subscribe", json=b.subscription())
        send = {"person": "kim", "kind": "followup", "actor": "lee-dev", "gig_id": "g-1"}
        r = await agent("POST", "/v1/push/send", json=send)
        assert r.json() == {"ok": True, "person": "kim", "devices": 3, "sent": 1, "gone": 1, "failed": 1,
                            "statuses": [410, 503, 201]}
        r = await agent("POST", "/v1/push/send", json=send)
        assert r.json()["devices"] == 2 and r.json()["statuses"] == [503, 201]   # a failure is kept and tried again
    run(setup, scenario, statuses={gone.endpoint: 410, busy.endpoint: 503})


def test_who_may_do_what(setup):
    b = Browser()

    async def scenario(person, agent, calls, pusher):
        assert (await agent("POST", "/v1/push/subscribe", json=b.subscription())).status_code == 403
        assert (await agent("POST", "/v1/push/test")).status_code == 403
        send = {"person": "kim", "kind": "posted", "actor": "lee-dev", "gig_id": "g-1"}
        assert (await person("POST", "/v1/push/send", json=send)).status_code == 403   # people cannot buzz people
        assert (await agent("POST", "/v1/push/send", json={**send, "person": "nobody"})).status_code == 404
        assert (await agent("POST", "/v1/push/send", json={**send, "kind": "claimed"})).status_code == 400
        assert (await agent("POST", "/v1/push/send", json={**send, "gig_id": "../../x"})).status_code == 400
        for bad in ({"endpoint": "https://evil.example/hook-abcdefghijkl", "keys": b.subscription()["keys"]},
                    {"endpoint": b.endpoint, "keys": {"p256dh": "AAAA", "auth": "AAAA"}}, {"endpoint": b.endpoint}):
            assert (await person("POST", "/v1/push/subscribe", json=bad)).status_code == 400, bad
        # a browser profile that a second person signs in on stops buzzing the first
        await person("POST", "/v1/push/subscribe", json=b.subscription())
        await person("POST", "/v1/push/subscribe", email="lee@example.com", json=b.subscription())
        assert pusher.count("kim") == 0 and pusher.count("lee") == 1
        assert calls == []
        r = await c_no_token(setup, pusher)
        assert r == 401
    run(setup, scenario)


async def c_no_token(setup, pusher):
    app = build_remote_app(setup["state"], poll_s=0.05, people=people(), push=pusher)
    async with httpx.AsyncClient(transport=httpx.ASGITransport(app=app), base_url="http://testserver") as c:
        return (await c.get("/v1/push/key")).status_code


def test_without_push_the_app_is_told_it_is_off(setup):
    async def scenario(person, agent, calls, pusher):
        assert (await person("GET", "/v1/push/key")).json() == {"ok": True, "enabled": False}
        assert (await person("POST", "/v1/push/subscribe", json=Browser().subscription())).status_code == 404
        assert (await agent("POST", "/v1/push/send", json={"person": "kim"})).status_code == 404
    run(setup, scenario, push=False)
