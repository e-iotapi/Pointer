// Carriers (lib included in each) that draw the whole kit on page 02: kit batches, then arranges grouped into calls.
// node libplan9e.mjs <finalDir> <work> [--only A,B]   writes <work>/lib_plan.json: {images:[{path,hash,abs}], carriers:[{name,png,hash,kind}]}
import { readFileSync, writeFileSync, mkdirSync } from 'node:fs';
import { join } from 'node:path';
import { pack } from './pack.mjs';
import { hashImages, imagePaths } from './images.mjs';
import { plan } from './run_kit.mjs';
const [out, work, ...rest] = process.argv.slice(2);
mkdirSync(work, { recursive: true });
const only = rest.includes('--only') ? rest[rest.indexOf('--only') + 1].split(',') : undefined;
const kit = JSON.parse(readFileSync(join(out, 'resolved', 'kit.json'), 'utf8'));
const { map, files } = hashImages(out, imagePaths(kit));
const p = plan(kit, map, { sections: only, limit: 180000 });
const carriers = [];
const put = (name, kind, data) => { const r = pack(kind, data); carriers.push({ name, png: r.pngPath, hash: r.hash, kind }); };
p.batches.forEach((b, i) => put('batch_' + i, 'kit', { components: b, images: map }));
for (let i = 0; i < p.arranges.length; i += 7) put('arr_' + i / 7, 'calls', { calls: p.arranges.slice(i, i + 7).map((a) => ({ fn: 'arrange', args: [a] })), images: map });
put('stack', 'call', { fn: 'stack', args: [p.names], images: map });
writeFileSync(join(work, 'lib_plan.json'), JSON.stringify({ images: files, carriers, order: p.names }, null, 1));
console.log(carriers.map((c) => c.name).join(' '), 'images', files.length, 'sections', p.names.length);
