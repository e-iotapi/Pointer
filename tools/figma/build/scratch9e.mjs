// Payloads for drawing screens (or any trees) on page 02 in a scratch section, and for measuring them.
// node scratch9e.mjs <finalDir> <work> <name> <section> <key,key,...>   key = screen.state.Device (resolved file stem)
import { readFileSync, writeFileSync, mkdirSync } from 'node:fs';
import { join } from 'node:path';
import { pack } from './pack.mjs';
import { hashImages } from './images.mjs';
const [out, work, name, section, keys] = process.argv.slice(2);
mkdirSync(work, { recursive: true });
const walk = (n, set) => { if (n.image) set.add(n.image); (n.c || []).forEach((c) => walk(c, set)); };
const screens = [], paths = new Set();
for (const key of keys.split(',')) {
  const [k, mode] = key.split(':'); // `:dark` draws the same tree as its own frame; setMode switches it afterwards
  const doc = JSON.parse(readFileSync(join(out, 'resolved', k + '.json'), 'utf8'));
  const [screen0, state, device] = k.split('.'), screen = mode ? screen0 + '_' + mode : screen0;
  walk(doc.tree, paths);
  screens.push({ screen, state, device, title: `${screen} / ${state} / ${device}`, src: 'scratch', tree: doc.tree });
}
const { map, files } = hashImages(out, [...paths].sort());
const p = pack('screens', { section, page: '02', screens, images: map });
writeFileSync(join(work, name + '.json'), JSON.stringify({ hash: p.hash, png: p.pngPath, images: files }));
console.log(JSON.stringify({ hash: p.hash, png: p.pngPath, images: files.length, bytes: readFileSync(p.pngPath).length }));
