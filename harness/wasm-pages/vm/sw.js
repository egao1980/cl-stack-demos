// Service worker: keeps the page, the runtime and the world in a cache named
// after the build, so the app starts with no network. A new build has a new
// CACHE name: its files are fetched on install, and the old cache is dropped
// when the new worker takes over (on the next start of the app). Only caches of
// this app are dropped: other pages of the same site have their own.
// APP_NAME, BUILD_ID and APP_FILES are filled in by the build. Every URL is
// relative, so the app works under any path of a static host.
const PREFIX = 'APP_NAME-';
const CACHE = PREFIX + 'BUILD_ID';
const FILES = ['./', APP_FILES];

self.addEventListener('install', (event) => {
  // no-cache: ask the server; the browser's own copy may be of the last build
  event.waitUntil(caches.open(CACHE).then((cache) => cache.addAll(FILES.map((file) => new Request(file, { cache: 'no-cache' })))));
});

self.addEventListener('activate', (event) => {
  event.waitUntil(
    caches.keys()
      .then((names) => Promise.all(names.filter((name) => name.startsWith(PREFIX) && name !== CACHE).map((name) => caches.delete(name))))
      .then(() => self.clients.claim()));
});

self.addEventListener('fetch', (event) => {
  if (event.request.method !== 'GET') return;
  event.respondWith(caches.open(CACHE).then((cache) => cache.match(event.request, { ignoreSearch: true })).then((hit) => hit || fetch(event.request)));
});
