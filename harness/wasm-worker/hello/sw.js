// Service worker: keeps the page, the runtime and the worlds in a cache named
// after the build, so the app starts with no network. A new build has a new
// CACHE name: its files are fetched on install, and the old cache is dropped
// when the new worker takes over (on the next start of the app).
// BUILD_ID and WORLD_FILES are filled in by the build.
const CACHE = 'wasm-hello-BUILD_ID';
const FILES = ['./', 'index.html', 'worker.js', 'miser-worker.js', 'miser-worker.wasm', 'manifest.webmanifest', 'icon.svg', WORLD_FILES];

self.addEventListener('install', (event) => {
  // no-cache: ask the server; the browser's own copy may be of the last build
  event.waitUntil(caches.open(CACHE).then((cache) => cache.addAll(FILES.map((file) => new Request(file, { cache: 'no-cache' })))));
});

self.addEventListener('activate', (event) => {
  event.waitUntil(
    caches.keys()
      .then((names) => Promise.all(names.filter((name) => name !== CACHE).map((name) => caches.delete(name))))
      .then(() => self.clients.claim()));
});

self.addEventListener('fetch', (event) => {
  if (event.request.method !== 'GET') return;
  // The query only picks the world (index.html?world=…).
  event.respondWith(caches.match(event.request, { ignoreSearch: true }).then((hit) => hit || fetch(event.request)));
});
