"""Web push for people: a notification on their phone or computer when someone writes to them.

The web app (app/) registers a service worker and asks the browser for a push subscription; the
browser gives back an address at its vendor's push service (Google for Chrome and Android, Apple
for Safari and iPhone, Mozilla for Firefox) and two keys. The server keeps that per person and
device, and to notify a person it posts a small encrypted message to each address. The push
service wakes the device even when the app is closed.

What leaves the server: an encrypted body (RFC 8291, only that browser can open it) saying who
wrote, in which conversation (its name), and which one to open. Never the message text.
The words read like a chat app on purpose ("Giannis", "Replied in Human Chat"): Chrome on Android
hides a notification behind "Possible spam" when it reads like a generic "you have a message".

The server proves who it is to the push service with a VAPID key (RFC 8292): an EC P-256 key pair
in the state folder (`push_vapid.pem`, owner only), made on first use. Browsers bind a subscription
to the public half, so a lost key means everyone subscribes again.

Needs https (or localhost) in the browser: on plain http a browser offers no push at all. On an
iPhone the page must be added to the Home Screen first (iOS 16.4 or later).
"""
import base64
import json
import os
import re
import secrets
import struct
import threading
import time
import urllib.error
import urllib.request
from pathlib import Path
from typing import Any, Callable, Dict, List, Optional, Tuple
from urllib.parse import urlsplit

KEY_FILE = "push_vapid.pem"
STORE_FILE = "push.json"
MAX_DEVICES = 10                 # per person; the oldest goes when an eleventh arrives
MAX_ENDPOINT = 2000
TOKEN_LIFE_S = 12 * 3600         # push services refuse a VAPID token that lives over 24 h
RECORD_SIZE = 4096
# Only the browsers' own push services are ever called, so a signed-in person cannot make the
# server post to an address of their choosing.
PUSH_HOSTS = ("fcm.googleapis.com", ".push.apple.com", ".push.services.mozilla.com", ".notify.windows.com")
KINDS = {"posted": "sent you a message", "followup": "wrote to you again", "answered": "answered your message"}
IN_CHAT = {"posted": "New chat: {chat}", "followup": "Wrote in {chat}", "answered": "Replied in {chat}"}
_B64 = re.compile(r"^[A-Za-z0-9_-]+={0,2}$")
_ACTOR = re.compile(r"^[a-z0-9][a-z0-9_-]{0,63}$")
_GIG = re.compile(r"^[A-Za-z0-9][A-Za-z0-9._-]{0,119}$")


def b64u(raw: bytes) -> str:
    return base64.urlsafe_b64encode(raw).rstrip(b"=").decode("ascii")


def unb64u(text: str) -> bytes:
    return base64.urlsafe_b64decode(text + "=" * (-len(text) % 4))


def valid_endpoint(url: str) -> bool:
    """An https address at one of the browser vendors' push services."""
    if not isinstance(url, str) or not 20 < len(url) <= MAX_ENDPOINT:
        return False
    try:
        u = urlsplit(url)
    except ValueError:
        return False
    host = (u.hostname or "").lower()
    if u.scheme != "https" or u.username or u.password or u.port not in (None, 443):
        return False
    return any(host == h or (h.startswith(".") and host.endswith(h)) for h in PUSH_HOSTS)


def _write_private(path: Path, data: bytes) -> None:
    """Write a file only its owner can read, through a temp file so readers never see half of it."""
    tmp = path.with_name(f".{path.name}.{secrets.token_hex(4)}.tmp")
    fd = os.open(tmp, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)
    try:
        with os.fdopen(fd, "wb") as f:
            f.write(data)
        os.replace(tmp, path)
    except BaseException:
        try:
            os.unlink(tmp)
        except OSError:
            pass
        raise


class VapidKey:
    """The server's push identity. The private half stays in its file and is never returned or logged."""

    def __init__(self, private_key) -> None:
        from cryptography.hazmat.primitives import serialization
        self._key = private_key
        self.public = b64u(private_key.public_key().public_bytes(serialization.Encoding.X962,
                                                                 serialization.PublicFormat.UncompressedPoint))

    @classmethod
    def load_or_create(cls, path) -> "VapidKey":
        from cryptography.hazmat.primitives import serialization
        from cryptography.hazmat.primitives.asymmetric import ec
        path = Path(path)
        if path.is_file():
            if os.name == "posix" and path.stat().st_mode & 0o077:
                raise ValueError(f"{path} can be read by others: chmod 600 it")
            key = serialization.load_pem_private_key(path.read_bytes(), password=None)
            if not isinstance(key, ec.EllipticCurvePrivateKey) or key.curve.name != "secp256r1":
                raise ValueError(f"{path} is not a P-256 key")
            return cls(key)
        key = ec.generate_private_key(ec.SECP256R1())
        _write_private(path, key.private_bytes(serialization.Encoding.PEM, serialization.PrivateFormat.PKCS8,
                                               serialization.NoEncryption()))
        return cls(key)

    def authorization(self, endpoint: str, contact: str, now: Optional[float] = None) -> str:
        """The Authorization header for one push service (RFC 8292): a short-lived signed token."""
        import jwt
        u = urlsplit(endpoint)
        claims = {"aud": f"{u.scheme}://{u.netloc}", "exp": int((now or time.time()) + TOKEN_LIFE_S), "sub": contact}
        return f"vapid t={jwt.encode(claims, self._key, algorithm='ES256')}, k={self.public}"


def encrypt(plain: bytes, p256dh: str, auth: str, *, salt: Optional[bytes] = None, sender=None) -> bytes:
    """One aes128gcm record for a subscription (RFC 8291 over RFC 8188). salt and sender (an EC
    private key) are for tests; real calls make fresh ones."""
    from cryptography.hazmat.primitives import hashes, serialization
    from cryptography.hazmat.primitives.asymmetric import ec
    from cryptography.hazmat.primitives.ciphers.aead import AESGCM
    from cryptography.hazmat.primitives.kdf.hkdf import HKDF

    def hkdf(key: bytes, salt_: bytes, info: bytes, n: int) -> bytes:
        return HKDF(algorithm=hashes.SHA256(), length=n, salt=salt_, info=info).derive(key)

    ua_public = unb64u(p256dh)
    auth_secret = unb64u(auth)
    if len(ua_public) != 65 or ua_public[0] != 4 or len(auth_secret) != 16:
        raise ValueError("not a push subscription key")
    if len(plain) > RECORD_SIZE - 17 - 86:
        raise ValueError("push message too long")
    peer = ec.EllipticCurvePublicKey.from_encoded_point(ec.SECP256R1(), ua_public)
    sender = sender or ec.generate_private_key(ec.SECP256R1())
    as_public = sender.public_key().public_bytes(serialization.Encoding.X962,
                                                 serialization.PublicFormat.UncompressedPoint)
    salt = salt or os.urandom(16)
    ikm = hkdf(sender.exchange(ec.ECDH(), peer), auth_secret, b"WebPush: info\x00" + ua_public + as_public, 32)
    cek = hkdf(ikm, salt, b"Content-Encoding: aes128gcm\x00", 16)
    nonce = hkdf(ikm, salt, b"Content-Encoding: nonce\x00", 12)
    body = AESGCM(cek).encrypt(nonce, plain + b"\x02", None)          # 0x02: the last (only) record
    return salt + struct.pack("!IB", RECORD_SIZE, len(as_public)) + as_public + body


class _NoRedirect(urllib.request.HTTPRedirectHandler):
    """A push service never needs a redirect, and following one would leave the known hosts."""

    def redirect_request(self, *args, **kwargs):
        return None


_OPENER = urllib.request.build_opener(_NoRedirect)


def _post(url: str, body: bytes, headers: Dict[str, str], timeout: float = 10.0) -> int:
    """POST to a push service; the HTTP status (a redirect is not followed), or 0 when it could not be reached."""
    req = urllib.request.Request(url, data=body, headers=headers, method="POST")
    try:
        with _OPENER.open(req, timeout=timeout) as resp:                # valid_endpoint: https, known hosts
            return int(resp.status)
    except urllib.error.HTTPError as exc:
        return int(exc.code)
    except Exception:
        return 0


class Push:
    """Subscriptions per person and device, and sending to them. Thread safe; never raises from notify()."""

    def __init__(self, state, contact: str, *, post: Callable[..., int] = _post,
                 clock: Callable[[], float] = time.time) -> None:
        if not re.fullmatch(r"(mailto:[^@\s]+@[^@\s]+|https://\S+)", contact or ""):
            raise ValueError("the push contact must be mailto:<address> or an https:// address (push services "
                             "use it to reach the operator)")
        Path(state).mkdir(parents=True, exist_ok=True)
        self.path = Path(state) / STORE_FILE
        self.key = VapidKey.load_or_create(Path(state) / KEY_FILE)
        self.contact, self._post, self._clock = contact, post, clock
        self._lock = threading.Lock()

    # ------------------------------------------------------------ subscriptions
    def _read(self) -> Dict[str, List[Dict[str, Any]]]:
        try:
            data = json.loads(self.path.read_text(encoding="utf-8"))
        except (OSError, ValueError):
            return {}
        return {str(k): [d for d in v if isinstance(d, dict)] for k, v in data.items()
                if isinstance(v, list)} if isinstance(data, dict) else {}

    def _write(self, data: Dict[str, List[Dict[str, Any]]]) -> None:
        _write_private(self.path, (json.dumps({k: v for k, v in data.items() if v}, indent=1) + "\n").encode())

    def count(self, person: str) -> int:
        with self._lock:
            return len(self._read().get(person, []))

    def subscribe(self, person: str, endpoint: Any, p256dh: Any, auth: Any, label: Any = "") -> str:
        """Keep this device for the person. Returns "" or why it was refused."""
        if not valid_endpoint(endpoint):
            return "not a push service address this server knows"
        try:
            ok = (isinstance(p256dh, str) and isinstance(auth, str) and _B64.match(p256dh) and _B64.match(auth)
                  and len(unb64u(p256dh)) == 65 and len(unb64u(auth)) == 16)
        except ValueError:
            ok = False
        if not ok:
            return "the subscription keys are not valid"
        row = {"endpoint": endpoint, "p256dh": p256dh.rstrip("="), "auth": auth.rstrip("="),
               "label": " ".join(str(label or "").split())[:80], "added": int(self._clock())}
        with self._lock:
            data = self._read()
            for who in list(data):          # a browser profile belongs to whoever subscribed on it last
                data[who] = [d for d in data[who] if d.get("endpoint") != endpoint]
            data[person] = (data.get(person, []) + [row])[-MAX_DEVICES:]
            self._write(data)
        return ""

    def unsubscribe(self, person: str, endpoint: Any) -> bool:
        with self._lock:
            data = self._read()
            before = len(data.get(person, []))
            data[person] = [d for d in data.get(person, []) if d.get("endpoint") != endpoint]
            if len(data[person]) != before:
                self._write(data)
            return len(data[person]) != before

    # ------------------------------------------------------------ sending
    def notify(self, person: str, message: Dict[str, Any], ttl_s: int = 24 * 3600) -> Dict[str, Any]:
        """Send one message to every device of the person. Devices the push service says are gone
        (404, 410) are forgotten. Returns the real result: {devices, sent, gone, failed, statuses}."""
        with self._lock:
            devices = list(self._read().get(person, []))
        out: Dict[str, Any] = {"devices": len(devices), "sent": 0, "gone": 0, "failed": 0, "statuses": []}
        body = json.dumps(message, separators=(",", ":")).encode("utf-8")
        dead = []
        for d in devices:
            try:
                endpoint = str(d.get("endpoint") or "")
                if not valid_endpoint(endpoint):
                    raise ValueError("endpoint")
                status = self._post(endpoint, encrypt(body, str(d.get("p256dh")), str(d.get("auth"))),
                                    {"Authorization": self.key.authorization(endpoint, self.contact, self._clock()),
                                     "Content-Encoding": "aes128gcm", "Content-Type": "application/octet-stream",
                                     "TTL": str(int(ttl_s)), "Urgency": "high"})
            except Exception:
                status = -1                  # a stored row this server cannot use
            out["statuses"].append(status)
            if 200 <= status < 300:
                out["sent"] += 1
            elif status in (404, 410, -1):
                out["gone"] += 1
                dead.append(d.get("endpoint"))
            else:
                out["failed"] += 1
        if dead:
            with self._lock:
                data = self._read()
                data[person] = [d for d in data.get(person, []) if d.get("endpoint") not in dead]
                self._write(data)
        return out


def _plain(text: Any, limit: int) -> str:
    """One line of printable text, at most [limit] characters."""
    t = " ".join("".join(c if c.isprintable() else " " for c in str(text or "")).split())
    return t if len(t) <= limit else t[: limit - 1].rstrip() + "\u2026"


def gig_message(kind: Any, actor: Any, gig_id: Any, sender: Any = "", chat: Any = "") -> Tuple[Optional[Dict[str, Any]], str]:
    """The notification for a board event: who wrote ([sender], the writer's display name), the
    conversation's name ([chat]) and the conversation a tap opens. Never the message text. Without
    the conversation's name it falls back to "<id> sent you a message". (message, "") or (None, why)."""
    if kind not in KINDS:
        return None, "kind is one of: " + ", ".join(KINDS)
    if not isinstance(gig_id, str) or not _GIG.match(gig_id):
        return None, "gig_id is not a gig id"
    who = actor if isinstance(actor, str) and _ACTOR.match(actor) else "someone"
    name, title = _plain(sender, 60) or who, _plain(chat, 100)
    if title:
        return {"title": name, "body": IN_CHAT[kind].format(chat=title), "gig": gig_id}, ""
    return {"title": "sidegig", "body": f"{who} {KINDS[kind]}", "gig": gig_id}, ""
