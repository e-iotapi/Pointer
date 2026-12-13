import { test } from 'node:test';
import assert from 'node:assert/strict';
import { mkdtempSync, mkdirSync, writeFileSync, readFileSync, copyFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import path from 'node:path';
import { gen } from '../../.github/scripts/sw_gen.mjs';

const swSrc = new URL('../../web/pointer_sw.js', import.meta.url).pathname;
function site(main = 'm1') {
  const d = mkdtempSync(path.join(tmpdir(), 'sw-'));
  mkdirSync(path.join(d, 'assets'));
  writeFileSync(path.join(d, 'index.html'), '<link href="https://www.gstatic.com/firebasejs/12.19.0/firebase-app.js"><script>import("https://www.gstatic.com/firebasejs/12.19.0/firebase-app.js")</script>');
  writeFileSync(path.join(d, 'main.dart.js'), main);
  writeFileSync(path.join(d, 'main.dart.js.map'), 'x');
  writeFileSync(path.join(d, 'assets', 'a.json'), '{}');
  mkdirSync(path.join(d, 'canvaskit', 'chromium'), { recursive: true });
  writeFileSync(path.join(d, 'canvaskit', 'canvaskit.wasm'), 'w');
  writeFileSync(path.join(d, 'canvaskit', 'chromium', 'canvaskit.wasm'), 'c');
  writeFileSync(path.join(d, 'canvaskit', 'skwasm.wasm'), 's');
  copyFileSync(swSrc, path.join(d, 'pointer_sw.js'));
  return d;
}
const manifest = (d) => JSON.parse(readFileSync(path.join(d, 'pointer_manifest.json'), 'utf8'));

test('lists every file with a hash, skips maps and itself, splits the engine variants, adds the SDK urls', () => {
  const d = site();
  gen(d);
  const m = manifest(d);
  assert.deepEqual(m.files.map((f) => f.u), ['assets/a.json', 'index.html', 'main.dart.js']);
  assert.ok(m.files.every((f) => /^[0-9a-f]{16}$/.test(f.h)));
  assert.deepEqual(m.engine.chromium.map((f) => f.u), ['canvaskit/chromium/canvaskit.wasm']);
  assert.deepEqual(m.engine.full.map((f) => f.u), ['canvaskit/canvaskit.wasm']);
  assert.deepEqual(m.ext, ['https://www.gstatic.com/firebasejs/12.19.0/firebase-app.js']);
});

test('build id is stamped into the worker, and changes with content', () => {
  const a = site('m1'), b = site('m2'), c = site('m1');
  gen(a); gen(b); gen(c);
  const id = (d) => manifest(d).build;
  assert.notEqual(id(a), id(b));
  assert.equal(id(a), id(c));
  assert.ok(readFileSync(path.join(a, 'pointer_sw.js'), 'utf8').includes(`const BUILD = '${id(a)}';`));
});

test('running twice on the same dir is stable', () => {
  const d = site();
  gen(d);
  const first = manifest(d).build;
  gen(d);
  assert.equal(manifest(d).build, first);
});
