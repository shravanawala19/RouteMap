const SHELL_CACHE = 'routemap-shell-v9';
const TILE_CACHE = 'routemap-tiles-v1';

self.addEventListener('install', (event) => {
  self.skipWaiting();
  event.waitUntil(
    caches.open(SHELL_CACHE).then((cache) =>
      cache.addAll([
        './',
        './index.html',
        './manifest.json',
        './favicon.png',
      ]).catch(() => {})
    )
  );
});

self.addEventListener('activate', (event) => {
  event.waitUntil(
    caches.keys().then((keys) =>
      Promise.all(
        keys
          .filter((k) => k.startsWith('routemap-shell-') && k !== SHELL_CACHE)
          .map((k) => caches.delete(k))
      )
    ).then(() => self.clients.claim())
  );
});

self.addEventListener('fetch', (event) => {
  if (event.request.method !== 'GET') return;
  const url = new URL(event.request.url);

  // Cache OpenStreetMap tiles permanently in TILE_CACHE for offline map reuse
  if (url.hostname.endsWith('tile.openstreetmap.org')) {
    event.respondWith(
      caches.open(TILE_CACHE).then(async (cache) => {
        const cached = await cache.match(event.request);
        if (cached) return cached;
        try {
          const resp = await fetch(event.request);
          if (resp.ok) cache.put(event.request, resp.clone());
          return resp;
        } catch (_) {
          return new Response('', { status: 504 });
        }
      })
    );
    return;
  }

  // Never intercept Firebase Auth proxy or API routes
  if (url.origin === self.location.origin &&
      (url.pathname.startsWith('/__/') || url.pathname.startsWith('/api/'))) {
    return;
  }

  // Same-origin app shell & Flutter JS/Wasm assets: network-first with offline cache fallback
  if (url.origin === self.location.origin) {
    event.respondWith(
      caches.open(SHELL_CACHE).then(async (cache) => {
        try {
          const resp = await fetch(event.request);
          if (resp.ok) cache.put(event.request, resp.clone());
          return resp;
        } catch (_) {
          const cached = await cache.match(event.request);
          return cached || caches.match('./index.html');
        }
      })
    );
  }
});
