// Offline cache. build.mjs fills in FILES as {path: sha256}. Entries are keyed by content
// hash, so an update downloads only what changed and applies the next time the app opens.
const FILES = /*FILES*/{};
const APP_CACHE = 'darkbox', FONT_CACHE = 'darkbox-fonts';
const root = new URL('./', self.location).href;
const keyOf = path => `${root}${path}?v=${FILES[path].slice(0, 12)}`;

// A CDN can briefly serve the previous deployment, so check content before keeping it.
async function fetchVerified(path) {
  const response = await fetch(keyOf(path), { cache: 'reload' });
  const digest = await crypto.subtle.digest('SHA-256', await response.clone().arrayBuffer());
  const hash = [...new Uint8Array(digest)].map(byte => byte.toString(16).padStart(2, '0')).join('');
  if (!response.ok || hash !== FILES[path]) throw new Error(`Unexpected content for ${path}`);
  await (await caches.open(APP_CACHE)).put(keyOf(path), response.clone());
  return response;
}

async function install() {
  const cache = await caches.open(APP_CACHE);
  const cached = new Set((await cache.keys()).map(request => request.url));
  const missing = Object.keys(FILES).filter(path => !cached.has(keyOf(path)));
  while (missing.length) await Promise.all(missing.splice(0, 12).map(fetchVerified));
  await self.skipWaiting();
}

async function activate() {
  const cache = await caches.open(APP_CACHE);
  const current = new Set(Object.keys(FILES).map(keyOf));
  for (const request of await cache.keys()) if (!current.has(request.url)) await cache.delete(request);
  await self.clients.claim();
}

async function serveApp(path, request) {
  const cached = await (await caches.open(APP_CACHE)).match(keyOf(path));
  return cached || fetchVerified(path).catch(() => fetch(request));
}

// Google Fonts: files never change, stylesheets are refreshed in the background.
async function serveFont(event) {
  const cache = await caches.open(FONT_CACHE);
  const cached = await cache.match(event.request);
  const fromNetwork = async () => {
    const response = await fetch(event.request);
    if (response.ok || response.type === 'opaque') await cache.put(event.request, response.clone());
    return response;
  };
  if (!cached) return fromNetwork();
  if (event.request.url.startsWith('https://fonts.googleapis.com/')) event.waitUntil(fromNetwork().catch(() => {}));
  return cached;
}

self.addEventListener('install', event => event.waitUntil(install()));
self.addEventListener('activate', event => event.waitUntil(activate()));
self.addEventListener('fetch', event => {
  if (event.request.method !== 'GET') return;
  const url = new URL(event.request.url);
  if (['fonts.googleapis.com', 'fonts.gstatic.com'].includes(url.hostname)) return event.respondWith(serveFont(event));
  if (!url.href.startsWith(root)) return;
  const path = decodeURIComponent(url.pathname).slice(new URL(root).pathname.length) || 'index.html';
  if (path in FILES) event.respondWith(serveApp(path, event.request));
});
