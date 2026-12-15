// Images the kit trees name: hash each distinct file (Figma's imageHash is the SHA-1 of the bytes).
// node images.mjs <outDir> [resolvedDir]  -> prints {files:[{path,hash,abs}], map:{treePath:hash}}; upload each file once with upload_assets.
import { createHash } from 'node:crypto';
import { readFileSync } from 'node:fs';
import { join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

export function imagePaths(kit) {
  const out = new Set();
  const walk = (n) => { if (n.image) out.add(n.image); (n.c || []).forEach(walk); };
  for (const c of kit.components) for (const v of c.variants) walk(v.tree);
  return [...out].sort();
}
export function hashImages(outDir, paths) {
  const byHash = new Map(), map = {};
  for (const p of paths) {
    const abs = join(outDir, p), hash = createHash('sha1').update(readFileSync(abs)).digest('hex');
    map[p] = hash;
    if (!byHash.has(hash)) byHash.set(hash, { path: p, hash, abs });
  }
  return { files: [...byHash.values()], map };
}
if (process.argv[1] && resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  const [out, res = join(out, 'resolved')] = process.argv.slice(2);
  const kit = JSON.parse(readFileSync(join(res, 'kit.json'), 'utf8'));
  console.log(JSON.stringify(hashImages(out, imagePaths(kit)), null, 1));
}
