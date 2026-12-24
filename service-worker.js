const CACHE_NAME = 'dogapp-shell-v33';
const SHELL = ['./', './index.html', './bio.html', './legge.html', './volantino.html', './volantino-dogapp.pdf', './Inno_Amici_di_Kalev.pdf', './images/illustrazione_inno_batti_cinque.webp', './icons/dogapp-qr.png', './icons/kalev-bottega.webp', './manifest.webmanifest', './icons/icon-192.png', './icons/icon-512.png'];

self.addEventListener('install', event => {
  event.waitUntil(caches.open(CACHE_NAME).then(cache => cache.addAll(SHELL)));
});

self.addEventListener('activate', event => {
  event.waitUntil(caches.keys().then(keys => Promise.all(
    keys.filter(key => key.startsWith('dogapp-shell-') && key !== CACHE_NAME)
      .map(key => caches.delete(key))
  )));
});

self.addEventListener('fetch', event => {
  if (event.request.method !== 'GET' || new URL(event.request.url).origin !== self.location.origin) return;

  if (event.request.mode === 'navigate') {
    event.respondWith(fetch(event.request).then(response => {
      const path = new URL(event.request.url).pathname;
      const shellPaths = [new URL('./', self.location).pathname, new URL('./index.html', self.location).pathname];
      if (response.ok && shellPaths.includes(path)) {
        event.waitUntil(caches.open(CACHE_NAME).then(cache => cache.put('./index.html', response.clone())));
      }
      return response;
    }).catch(() => caches.match(event.request).then(response => response || caches.match('./index.html'))));
  } else {
    event.respondWith(caches.match(event.request).then(response => response || fetch(event.request)));
  }
});
