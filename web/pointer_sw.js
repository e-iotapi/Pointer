// Pointer's service worker: opens the app offline from a fully closed state.
// .github/scripts/sw_gen.mjs stamps BUILD below and writes pointer_manifest.json after
// `flutter build web`; without a manifest this worker never installs (dormant).
//
// One cache per build, filled atomically on install. No eager activation (no
// skip-waiting, no claim): the old worker keeps serving the old build to old tabs
// (part files are not content-hashed, so a new part must never meet an old
// main), and the next cold open activates the new worker and deletes the old
// cache. Everything cached is served cache first, shell included, so one
// page load never mixes two builds.
const BUILD = '__BUILD__';
const SCOPE = new URL(self.registration.scope).pathname;
const PREFIX = `pointer-${SCOPE}-`;
const NAME = PREFIX + BUILD;
const GSTATIC = 'https://www.gstatic.com/firebasejs/';

const clearAll = async () => {
  for (const k of await caches.keys()) if (k.startsWith(PREFIX)) await caches.delete(k);
};

// Whether [res] is the file the manifest lists: [h] is the first 16 hex digits of its SHA-256
// (sw_gen.mjs). A file from another build, or cut short, must not go into this build's cache.
async function intact(res, h) {
  const d = new Uint8Array(await crypto.subtle.digest('SHA-256', await res.clone().arrayBuffer()));
  return Array.from(d, (b) => b.toString(16).padStart(2, '0')).join('').startsWith(h);
}

async function install() {
  // A network error or a 5xx throws: the install fails and is retried on a
  // later update check. A 404, or a 200 that is not JSON (an SPA fallback), is "no manifest".
  const r = await fetch('pointer_manifest.json', { cache: 'no-store' });
  if (!r.ok && r.status !== 404) throw new Error(`manifest: ${r.status}`); // 429, 403, 5xx: retry later, never a kill
  const m = r.ok ? await r.json().catch(() => null) : null;
  // No manifest, a kill switch, or an unstamped worker: remove ourselves.
  if (!m || m.off || !Array.isArray(m.files) || BUILD.startsWith('__')) {
    await clearAll();
    await self.registration.unregister();
    throw new Error('pointer_sw: off');
  }
  await caches.delete(NAME);
  const cache = await caches.open(NAME);
  // One engine variant, the one Flutter's loader will pick in this browser,
  // inside the same atomic set. Flutter also wants ImageDecoder on Blink, but ImageDecoder
  // is not exposed in a service worker (adding it picks 'full' on Chrome and breaks offline). (No variant listed: nothing extra.)
  const variant = self.Intl?.v8BreakIterator && self.Intl?.Segmenter ? 'chromium' : 'full';
  // Not checked: the SDK files, which have no hash (other host, version in the URL), and HTML,
  // which a host may rewrite on the way (an analytics or e-mail setting in its dashboard): a check
  // there would stop every install at the flip of that switch. (31 Dec 2026: served unchanged.)
  const jobs = [
    ...[...m.files, ...(m.engine?.[variant] || [])].map((f) => [
      new Request(f.u, { cache: 'no-cache' }), f.u, f.u.endsWith('.html') ? null : f.h,
    ]),
    ...(m.ext || []).map((u) => [new Request(u, { mode: 'cors', cache: 'default' }), u, null]),
  ];
  try {
    let i = 0;
    await Promise.all(
      Array.from({ length: 6 }, async () => {
        while (i < jobs.length) {
          const [req, key, hash] = jobs[i++];
          const res = await fetch(req);
          if (!res.ok) throw new Error(`${key}: ${res.status}`);
          if (hash && !(await intact(res, hash))) throw new Error(`${key}: not the file in the manifest`);
          // A redirected response cannot answer a navigation.
          await cache.put(key, res.redirected ? new Response(res.body, res) : res);
        }
      }),
    );
  } catch (e) {
    await caches.delete(NAME); // all or nothing
    throw e;
  }
}

self.addEventListener('install', (e) => e.waitUntil(install()));

self.addEventListener('activate', (e) =>
  e.waitUntil(
    (async () => {
      for (const k of await caches.keys()) if (k.startsWith(PREFIX) && k !== NAME) await caches.delete(k);
    })(),
  ),
);

self.addEventListener('fetch', (e) => {
  const req = e.request;
  if (req.method !== 'GET' || req.headers.has('range')) return;
  const url = new URL(req.url);
  let key;
  if (url.origin === location.origin) {
    // Out of scope never reaches us; the sign-in helper and the manifest do.
    if (!url.pathname.startsWith(SCOPE) || url.pathname.includes('/__/auth/')) return;
    if (url.pathname.endsWith('/pointer_manifest.json') || url.pathname.endsWith('/pointer_sw.js')) return;
    key = req.mode === 'navigate' ? SCOPE + 'index.html' : req; // query ignored: canvaskit.wasm?retry=
  } else if (req.url.startsWith(GSTATIC) && /\.js$/.test(url.pathname)) {
    key = req;
  } else return;
  e.respondWith(
    caches
      .match(key, { cacheName: NAME, ignoreSearch: true })
      .then((hit) => hit || fetch(req)),
  );
});
