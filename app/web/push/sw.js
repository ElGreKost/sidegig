// The notifications worker of the people app. It lives in its own folder (scope push/), apart from
// Flutter's own worker, so neither replaces the other. It does two things: show the notification a
// push carries, and open the conversation when the notification is tapped.
//
// A push carries {title, body, gig}: who wrote and which conversation, never what was written.
'use strict';

const ROOT = new URL('../', self.location.href).href;
const GIG = /^[A-Za-z0-9][A-Za-z0-9._-]{0,119}$/;

self.addEventListener('install', () => self.skipWaiting());
self.addEventListener('activate', (event) => event.waitUntil(self.clients.claim()));

self.addEventListener('push', (event) => {
  let d = {};
  try {
    d = event.data ? event.data.json() : {};
  } catch (_) {
    d = {};
  }
  const gig = typeof d.gig === 'string' && GIG.test(d.gig) ? d.gig : '';
  const title = typeof d.title === 'string' && d.title ? d.title.slice(0, 60) : 'sidegig';
  const body = typeof d.body === 'string' && d.body ? d.body.slice(0, 160) : 'You have a new message';
  // One notification per conversation: a second message on it replaces the first and buzzes again.
  event.waitUntil(self.registration.showNotification(title, {
    body: body,
    tag: gig ? 'gig-' + gig : 'sidegig',
    renotify: true,
    icon: ROOT + 'icons/Icon-192.png',
    data: {gig: gig},
  }));
});

self.addEventListener('notificationclick', (event) => {
  event.notification.close();
  const gig = (event.notification.data && event.notification.data.gig) || '';
  event.waitUntil((async () => {
    const all = await self.clients.matchAll({type: 'window', includeUncontrolled: true});
    const open = all.find((c) => c.url.startsWith(ROOT));
    if (open) {
      // The app is open: tell it which conversation, then bring it to the front.
      if (gig) open.postMessage({type: 'sidegig-open-gig', gig: gig});
      return open.focus();
    }
    return self.clients.openWindow(gig ? ROOT + '#/gig/' + gig : ROOT);
  })());
});
