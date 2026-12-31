// web/pointer_sw.js, its install step, on a build sw_gen.mjs made and a fake network and cache.
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { copyFileSync, mkdirSync, mkdtempSync, readFileSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import path from 'node:path';
import vm from 'node:vm';
import { gen } from '../../.github/scripts/sw_gen.mjs';

const SW = new URL('../../web/pointer_sw.js', import.meta.url).pathname;
const SDK = 'https://www.gstatic.com/firebasejs/12.19.0/firebase-app.js';
const BASE = 'https://pointer.test/calculator/';

function build() {
  const d = mkdtempSync(path.join(tmpdir(), 'sw-'));
  mkdirSync(path.join(d, 'canvaskit', 'chromium'), { recursive: true });
  const files = {
    'index.html': `<script>import("${SDK}")</script>`, 'main.dart.js': 'main', 'main.dart.js_1.part.js': 'part',
    'canvaskit/canvaskit.wasm': 'full engine', 'canvaskit/chromium/canvaskit.wasm': 'chromium engine',
  };
  for (const [f, text] of Object.entries(files)) writeFileSync(path.join(d, f), text);
  copyFileSync(SW, path.join(d, 'pointer_sw.js'));
  gen(d);
  return d;
}

/// Runs the install of the worker in [dir]; [served] replaces what the host sends for a file.
async function install(dir, served = {}, stores = new Map()) {
  const src = readFileSync(path.join(dir, 'pointer_sw.js'), 'utf8');
  const listeners = {};
  let unregistered = false;
  const self = {
    registration: { scope: BASE, unregister: async () => { unregistered = true; } },
    addEventListener: (n, f) => { listeners[n] = f; },
    Intl: {},
  };
  const caches = {
    keys: async () => [...stores.keys()],
    delete: async (k) => stores.delete(k),
    open: async (k) => {
      if (!stores.has(k)) stores.set(k, new Map());
      return { put: async (key, res) => void stores.get(k).set(key, await res.text()) };
    },
  };
  const fetch = async (req) => {
    const u = typeof req === 'string' ? req : req.url;
    const name = u.replace(BASE, '');
    if (name in served) return served[name] === null ? new Response('gone', { status: 404 }) : new Response(served[name]);
    return u === SDK ? new Response('sdk') : new Response(readFileSync(path.join(dir, name)));
  };
  // The worker asks for relative addresses; Node's Request needs whole ones.
  class Req extends Request { constructor(u, o = {}) { super(new URL(u, BASE), { ...o, mode: undefined }); } }
  vm.runInNewContext(src, { self, caches, fetch, Request: Req, Response, URL, crypto, Uint8Array, Array, Promise, Error, location: { origin: 'https://pointer.test' } });
  let work;
  listeners.install({ waitUntil: (p) => { work = p; } });
  const error = await work.then(() => null, (e) => e);
  return { error, stores, unregistered, name: `pointer-/calculator/-${src.match(/const BUILD = '([^']+)'/)[1]}` };
}

test('a build served as it was made is cached whole, the SDK file (no hash) included', async () => {
  const r = await install(build());
  assert.equal(r.error, null);
  assert.deepEqual([...r.stores.get(r.name).keys()].sort(), ['canvaskit/canvaskit.wasm', SDK, 'index.html', 'main.dart.js', 'main.dart.js_1.part.js'].sort());
  assert.equal(r.stores.get(r.name).get('main.dart.js'), 'main'); // the body is still there after the check
});

for (const [what, file, body] of [['the main file', 'main.dart.js', 'main of another build'], ['a deferred part', 'main.dart.js_1.part.js', 'par'],
  ['the engine', 'canvaskit/canvaskit.wasm', 'full engin'], ['an error page sent as 200', 'main.dart.js', '<!DOCTYPE html>']]) {
  test(`${what} with other bytes stops the install; the working cache stays and no half one is left`, async () => {
    const old = new Map([['pointer-/calculator/-old', new Map([['main.dart.js', 'old main']])]]);
    const r = await install(build(), { [file]: body }, old);
    assert.match(String(r.error), new RegExp(`${file.replaceAll('.', '\\.')}: not the file in the manifest`));
    assert.deepEqual([...r.stores.keys()], ['pointer-/calculator/-old']);
    assert.equal(r.stores.get('pointer-/calculator/-old').get('main.dart.js'), 'old main');
    assert.equal(r.unregistered, false); // tried again at the next update check
  });
}

test('HTML the host rewrote is accepted: only its hash is left unchecked', async () => {
  const r = await install(build(), { 'index.html': '<html>with a script from the host</html>' });
  assert.equal(r.error, null);
  assert.match(r.stores.get(r.name).get('index.html'), /from the host/);
});

test('without a manifest the worker removes itself, as before', async () => {
  const r = await install(build(), { 'pointer_manifest.json': null });
  assert.match(String(r.error), /off/);
  assert.equal(r.unregistered, true);
});
