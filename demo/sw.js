// Jeddah Yard — lets phones and computers install the app. Always loads the newest version when online.
const C = 'copy-demo-v8';
self.addEventListener('install', e => { self.skipWaiting(); e.waitUntil(caches.open(C).then(c => c.addAll(['./', './index.html', './config.js', './manifest.webmanifest', './icon-192.png', './icon-512.png']).catch(() => {}))); });
self.addEventListener('activate', e => { e.waitUntil(caches.keys().then(k => Promise.all(k.filter(x => x !== C && x.startsWith('copy-demo-')).map(x => caches.delete(x)))).then(() => self.clients.claim())); });
self.addEventListener('fetch', e => {
  const u = new URL(e.request.url);
  if (e.request.method !== 'GET' || u.origin !== location.origin) return; // database traffic is never cached
  if (u.searchParams.has('vc') || e.request.headers.has('range')) return; // v222: version checks go straight to the network and are never stored
  e.respondWith(fetch(e.request).then(r => { const cp = r.clone(); caches.open(C).then(c => c.put(e.request, cp)); return r; }).catch(() => caches.match(e.request)));
});
// v165: tapping a notification (e.g. a new exit request) brings the app to the front and opens the requests
self.addEventListener('notificationclick', e => {
  e.notification.close();
  if (e.action === 'ok') return; // v182: «Done» only closes the notice
  const go = (e.notification.data && e.notification.data.go) || ((e.notification.tag || '').startsWith('azone-req') ? 'req' : '');
  e.waitUntil(self.clients.matchAll({ type: 'window', includeUncontrolled: true }).then(L => {
    const w = L.find(c => c.url.startsWith(self.registration.scope));
    if (w) { if (go) w.postMessage({ go }); return w.focus(); }
    if (go === 'req') return self.clients.openWindow('./?go=req');
    return self.clients.openWindow('./');
  }));
});
// v167: a notification sent by the server (exit request, new version) — shown even when the app is closed
self.addEventListener('push', e => {
  let d = {};
  try { d = e.data ? e.data.json() : {}; } catch (x) { d = { body: e.data ? e.data.text() : '' }; }
  e.waitUntil(self.registration.showNotification(d.title || 'Azones', {
    body: d.body || '', icon: 'icon-192.png', badge: 'icon-192.png', tag: d.tag || 'azone', renotify: true,
    vibrate: [180, 80, 180], data: { go: d.go || '' }, dir: 'auto', lang: 'ar'
  }));
});
