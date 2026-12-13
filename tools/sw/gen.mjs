// Post-build step: node tools/sw/gen.mjs build/web
// Writes build/web/pointer_manifest.json (every file with its hash, plus the
// Firebase SDK URLs from index.html) and stamps the build id into
// build/web/pointer_sw.js, so the worker changes byte for byte on every
// content change (a browser only updates a worker whose bytes differ).
// Without this step the worker is dormant (web/pointer_sw.js).
import { createHash } from 'node:crypto';
import { readdirSync, readFileSync, writeFileSync, statSync } from 'node:fs';
import path from 'node:path';

const sha = (b) => createHash('sha256').update(b).digest('hex');
// Not cached: the worker and manifest themselves, source maps, debug symbols,
// and the engine builds the JS app never loads (skwasm is for --wasm builds;
// webparagraph and wimp are not picked by the loader). Both canvaskit variants
// stay: Chromium loads canvaskit/chromium/, Firefox and Safari canvaskit/.
// ponytail: ~7 MB of the other variant is cached per browser; filter by user agent if that matters.
const SKIP = /(^|\/)(pointer_sw\.js|pointer_manifest\.json|\.last_build_id)$|\.(map|symbols)$|^canvaskit\/(skwasm|webparagraph\/|wimp)/;

export function gen(dir) {
  const walk = (d) =>
    readdirSync(d, { withFileTypes: true }).flatMap((e) =>
      e.isDirectory() ? walk(path.join(d, e.name)) : [path.join(d, e.name)],
    );
  const files = walk(dir)
    .map((f) => path.relative(dir, f).split(path.sep).join('/'))
    .filter((u) => !SKIP.test(u))
    .sort()
    .map((u) => ({ u, h: sha(readFileSync(path.join(dir, u))).slice(0, 16), n: statSync(path.join(dir, u)).size }));
  // The SDK files index.html imports at startup, cached with the build or the
  // app cannot open offline once the HTTP cache drops them.
  const html = readFileSync(path.join(dir, 'index.html'), 'utf8');
  const ext = [...new Set(html.match(/https:\/\/www\.gstatic\.com\/firebasejs\/[\d.]+\/[\w-]+\.js/g) ?? [])].sort();
  const sw = readFileSync(path.join(dir, 'pointer_sw.js'), 'utf8');
  const src = sw.replace(/const BUILD = '[^']*';/, "const BUILD = '__BUILD__';");
  const build = sha([...files.map((f) => `${f.u}:${f.h}`), ...ext, sha(src)].join('\n')).slice(0, 16);
  writeFileSync(path.join(dir, 'pointer_sw.js'), src.replace('__BUILD__', build));
  const manifest = { build, files: files.map(({ u, h }) => ({ u, h })), ext };
  writeFileSync(path.join(dir, 'pointer_manifest.json'), JSON.stringify(manifest));
  return { build, count: files.length + ext.length, bytes: files.reduce((a, f) => a + f.n, 0) };
}

if (process.argv[1] === new URL(import.meta.url).pathname) {
  const dir = process.argv[2];
  if (!dir) throw new Error('usage: node tools/sw/gen.mjs build/web');
  const r = gen(dir);
  console.log(`pointer_manifest.json: build ${r.build}, ${r.count} files, ${(r.bytes / 1e6).toFixed(1)} MB`);
}
