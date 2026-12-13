// Post-build step: node .github/scripts/sw_gen.mjs build/web
// Writes build/web/pointer_manifest.json (every file with its hash, plus the
// Firebase SDK URLs from index.html) and stamps the build id into
// build/web/pointer_sw.js, so the worker changes byte for byte on every
// content change (a browser only updates a worker whose bytes differ).
// Without this step the worker is dormant (web/pointer_sw.js).
import { createHash } from 'node:crypto';
import { readdirSync, readFileSync, writeFileSync, statSync } from 'node:fs';
import path from 'node:path';

const sha = (b) => createHash('sha256').update(b).digest('hex');
// Not in `files`: the worker and manifest themselves, source maps, debug
// symbols, and canvaskit/ (a browser loads one engine variant: it goes in
// `engine`, and the worker precaches only the variant it will use).
const SKIP = /(^|\/)(pointer_sw\.js|pointer_manifest\.json|\.last_build_id)$|\.(map|symbols)$|^canvaskit\//;
// The two engines the JS app picks between (Flutter: chromium/ when the
// browser has Intl.v8BreakIterator and Intl.Segmenter, else the full one).
// skwasm, webparagraph and wimp are never loaded by this build.
const VARIANT = { chromium: /^canvaskit\/chromium\/canvaskit\.(js|wasm)$/, full: /^canvaskit\/canvaskit\.(js|wasm)$/ };

export function gen(dir) {
  const walk = (d) =>
    readdirSync(d, { withFileTypes: true }).flatMap((e) =>
      e.isDirectory() ? walk(path.join(d, e.name)) : [path.join(d, e.name)],
    );
  const all = walk(dir).map((f) => path.relative(dir, f).split(path.sep).join('/')).sort();
  const entry = (u) => ({ u, h: sha(readFileSync(path.join(dir, u))).slice(0, 16), n: statSync(path.join(dir, u)).size });
  const files = all.filter((u) => !SKIP.test(u)).map(entry);
  const engine = Object.fromEntries(Object.entries(VARIANT).map(([k, re]) => [k, all.filter((u) => re.test(u)).map(entry)]));
  // The SDK files index.html imports at startup, cached with the build or the
  // app cannot open offline once the HTTP cache drops them.
  const html = readFileSync(path.join(dir, 'index.html'), 'utf8');
  const ext = [...new Set(html.match(/https:\/\/www\.gstatic\.com\/firebasejs\/[\d.]+\/[\w-]+\.js/g) ?? [])].sort();
  const sw = readFileSync(path.join(dir, 'pointer_sw.js'), 'utf8');
  const src = sw.replace(/const BUILD = '[^']*';/, "const BUILD = '__BUILD__';");
  const build = sha([...files.map((f) => `${f.u}:${f.h}`), ...Object.values(engine).flat().map((f) => `${f.u}:${f.h}`), ...ext, sha(src)].join('\n')).slice(0, 16);
  writeFileSync(path.join(dir, 'pointer_sw.js'), src.replace('__BUILD__', build));
  const slim = (l) => l.map(({ u, h }) => ({ u, h }));
  const manifest = { build, files: slim(files), engine: { chromium: slim(engine.chromium), full: slim(engine.full) }, ext };
  writeFileSync(path.join(dir, 'pointer_manifest.json'), JSON.stringify(manifest));
  const sum = (l) => l.reduce((a, f) => a + f.n, 0);
  return { build, count: files.length + ext.length, bytes: sum(files), chromium: sum(engine.chromium), full: sum(engine.full) };
}

if (process.argv[1] === new URL(import.meta.url).pathname) {
  const dir = process.argv[2];
  if (!dir) throw new Error('usage: node .github/scripts/sw_gen.mjs build/web');
  const r = gen(dir);
  console.log(`pointer_manifest.json: build ${r.build}, ${r.count} files, ${(r.bytes / 1e6).toFixed(1)} MB (+ engine ${(r.chromium / 1e6).toFixed(1)} chromium or ${(r.full / 1e6).toFixed(1)} full)`);
}
