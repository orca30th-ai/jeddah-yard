// Jeddah Yard — lets phones and computers install the app. Always loads the newest version when online.
const C = 'yard-shell-v5';
self.addEventListener('install', e => { self.skipWaiting(); e.waitUntil(caches.open(C).then(c => c.addAll(['./', './index.html', './config.js', './manifest.webmanifest', './icon-192.png', './icon-512.png']).catch(() => {}))); });
self.addEventListener('activate', e => { e.waitUntil(caches.keys().then(k => Promise.all(k.filter(x => x !== C).map(x => caches.delete(x)))).then(() => self.clients.claim())); });
self.addEventListener('fetch', e => {
  const u = new URL(e.request.url);
  if (e.request.method !== 'GET' || u.origin !== location.origin) return; // database traffic is never cached
  e.respondWith(fetch(e.request).then(r => { const cp = r.clone(); caches.open(C).then(c => c.put(e.request, cp)); return r; }).catch(() => caches.match(e.request)));
});
// v165: tapping a notification (e.g. a new exit request) brings the app to the front and opens the requests
self.addEventListener('notificationclick', e => {
  e.notification.close();
  const go = (e.notification.tag || '') === 'azone-req' ? 'req' : '';
  e.waitUntil(self.clients.matchAll({ type: 'window', includeUncontrolled: true }).then(L => {
    const w = L.find(c => c.url.startsWith(self.registration.scope));
    if (w) { if (go) w.postMessage({ go }); return w.focus(); }
    return self.clients.openWindow('./');
  }));
});
