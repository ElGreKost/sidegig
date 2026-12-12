// Browser side of notifications for the people app: window.sidegigPush, called from Dart
// (lib/notify/push_web.dart). Every function answers with a JSON string and never throws.
//
// States: "insecure" (plain http: browsers offer no push there), "home-screen" (an iPhone or iPad
// where the page is not on the Home Screen yet), "unsupported", "blocked" (the person said no in the
// browser), "off", "on".
(function () {
  'use strict';
  const SW = 'push/sw.js';
  const SCOPE = 'push/';
  let listener = null;
  let pending = '';

  function supported() {
    return 'serviceWorker' in navigator && 'PushManager' in window && 'Notification' in window;
  }

  function appleTouch() {
    return /iphone|ipad|ipod/i.test(navigator.userAgent) ||
        (navigator.platform === 'MacIntel' && navigator.maxTouchPoints > 1);
  }

  function installed() {
    return navigator.standalone === true || window.matchMedia('(display-mode: standalone)').matches;
  }

  function keyBytes(b64) {
    const s = atob(b64.replace(/-/g, '+').replace(/_/g, '/') + '='.repeat((4 - b64.length % 4) % 4));
    return Uint8Array.from(s, (c) => c.charCodeAt(0));
  }

  function sameKey(sub, bytes) {
    const k = sub.options && sub.options.applicationServerKey;
    if (!k) return true;
    const have = new Uint8Array(k);
    return have.length === bytes.length && have.every((v, i) => v === bytes[i]);
  }

  // A short name for this device in the list the server keeps, for example "Chrome on Android".
  function label() {
    const ua = navigator.userAgent;
    const browser = /Edg\//.test(ua) ? 'Edge' : /Firefox\//.test(ua) ? 'Firefox' :
        /Chrome\//.test(ua) ? 'Chrome' : /Safari\//.test(ua) ? 'Safari' : 'Browser';
    const os = /Android/.test(ua) ? 'Android' : appleTouch() ? 'iPhone or iPad' : /Windows/.test(ua) ? 'Windows' :
        /Mac OS X/.test(ua) ? 'Mac' : /Linux/.test(ua) ? 'Linux' : 'a device';
    return browser + ' on ' + os;
  }

  // pushManager.subscribe needs an active worker; navigator.serviceWorker.ready would wait for a
  // worker that controls this page, which ours (scope push/) never does.
  async function registration() {
    const reg = await navigator.serviceWorker.register(SW, {scope: SCOPE});
    if (reg.active) return reg;
    const w = reg.installing || reg.waiting;
    if (w) {
      await new Promise((done) => {
        const check = () => { if (w.state === 'activated' || w.state === 'redundant') done(); };
        w.addEventListener('statechange', check);
        check();
      });
    }
    return reg;
  }

  async function subscription() {
    const reg = await navigator.serviceWorker.getRegistration(SCOPE);
    return reg ? await reg.pushManager.getSubscription() : null;
  }

  async function state() {
    if (!window.isSecureContext) return 'insecure';
    if (!supported()) return appleTouch() && !installed() ? 'home-screen' : 'unsupported';
    if (Notification.permission === 'denied') return 'blocked';
    return Notification.permission === 'granted' && (await subscription()) ? 'on' : 'off';
  }

  function packed(sub) {
    return {subscription: sub.toJSON(), label: label()};
  }

  async function answer(fn) {
    try {
      return JSON.stringify(await fn());
    } catch (e) {
      return JSON.stringify({error: String((e && e.message) || e).slice(0, 200)});
    }
  }

  if ('serviceWorker' in navigator) {
    navigator.serviceWorker.addEventListener('message', (event) => {
      const d = event.data;
      if (!d || d.type !== 'sidegig-open-gig' || typeof d.gig !== 'string') return;
      if (listener) listener(d.gig); else pending = d.gig;
    });
  }

  window.sidegigPush = {
    state: () => answer(async () => ({state: await state()})),

    // Call from a tap: browsers show the permission question only then.
    enable: (key) => {
      // Safari shows the question only when it is asked inside the tap itself, so ask before any wait.
      let asked = null;
      try {
        if (window.isSecureContext && supported() && Notification.permission === 'default') {
          asked = Notification.requestPermission();
        }
      } catch (_) {
        asked = null;
      }
      return answer(async () => {
        if (asked) await asked;
        const first = await state();
        if (first !== 'off' && first !== 'on') return {state: first};
        if (Notification.permission !== 'granted') return {state: 'off'};
        const reg = await registration();
        const bytes = keyBytes(key);
        let sub = await reg.pushManager.getSubscription();
        if (sub && !sameKey(sub, bytes)) {       // the server's key changed: the old subscription is dead
          await sub.unsubscribe();
          sub = null;
        }
        if (!sub) sub = await reg.pushManager.subscribe({userVisibleOnly: true, applicationServerKey: bytes});
        return {state: 'on', ...packed(sub)};
      });
    },

    // The subscription this browser holds now, so the app can hand it to the server again on load.
    current: () => answer(async () => {
      const s = await state();
      const sub = s === 'on' ? await subscription() : null;
      return sub ? {state: s, ...packed(sub)} : {state: s};
    }),

    disable: () => answer(async () => {
      const sub = supported() ? await subscription() : null;
      const endpoint = sub ? sub.endpoint : '';
      if (sub) await sub.unsubscribe();
      return {state: await state(), endpoint: endpoint};
    }),

    // A tap on a notification while the app is open: fn(gigId).
    listen: (fn) => {
      listener = fn;
      if (pending) {
        const g = pending;
        pending = '';
        fn(g);
      }
    },
  };
})();
