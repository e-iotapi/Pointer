// Packs a lib + payload into a PNG (private chunk ptRj) and a short loader for use_figma.
import { deflateSync } from 'node:zlib';
import { createHash } from 'node:crypto';
import { readFileSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';

const LIB = join(dirname(fileURLToPath(import.meta.url)), 'lib.js');
const CRC = Array.from({ length: 256 }, (_, n) => { let c = n; for (let k = 0; k < 8; k++) c = c & 1 ? 0xedb88320 ^ (c >>> 1) : c >>> 1; return c >>> 0; });
const crc = (b) => { let c = 0xffffffff; for (const x of b) c = CRC[(c ^ x) & 255] ^ (c >>> 8); return (c ^ 0xffffffff) >>> 0; };
function chunk(type, data) {
  const t = Buffer.from(type, 'latin1'), len = Buffer.alloc(4), sum = Buffer.alloc(4);
  len.writeUInt32BE(data.length); sum.writeUInt32BE(crc(Buffer.concat([t, data])));
  return Buffer.concat([len, t, data, sum]);
}
const ihdr = Buffer.from([0, 0, 0, 1, 0, 0, 0, 1, 8, 6, 0, 0, 0]);

export function pngBytes(kind, data, lib = readFileSync(LIB, 'utf8')) {
  return Buffer.concat([
    Buffer.from([137, 80, 78, 71, 13, 10, 26, 10]),
    chunk('IHDR', ihdr),
    chunk('ptRj', Buffer.from(JSON.stringify({ lib, kind, data }), 'utf8')),
    chunk('IDAT', deflateSync(Buffer.from([0, 0, 0, 0, 0]))),
    chunk('IEND', Buffer.alloc(0)),
  ]);
}

// The decoder is by hand: Figma has no TextDecoder, and apply() stops at 65,534 arguments.
// `pageId`: the page upload_assets put the carrier on (a use_figma call starts on the first page).
export const loader = (hash, pageId) =>
  `const h=${JSON.stringify(hash)};const b=await figma.getImageByHash(h).getBytesAsync();let p=8,s=null;` +
  `while(p<b.length){const n=(b[p]<<24|b[p+1]<<16|b[p+2]<<8|b[p+3])>>>0;if(b[p+4]==112&&b[p+5]==116&&b[p+6]==82&&b[p+7]==106){s=b.subarray(p+8,p+8+n);break}p+=12+n}` +
  `let o='',i=0;while(i<s.length){let c=s[i++];if(c>127){if(c<224)c=(c&31)<<6|s[i++]&63;else if(c<240)c=(c&15)<<12|(s[i++]&63)<<6|s[i++]&63;else c=(c&7)<<18|(s[i++]&63)<<12|(s[i++]&63)<<6|s[i++]&63}o+=String.fromCodePoint(c)}` +
  `const d=JSON.parse(o);const cp=${pageId ? `await figma.getNodeByIdAsync(${JSON.stringify(pageId)})` : 'figma.currentPage'};let r;try{r=await new Function('figma','data',d.lib)(figma,{kind:d.kind,data:d.data})}finally{` +
  `try{await figma.setCurrentPageAsync(cp);cp.findAll(n=>Array.isArray(n.fills)&&n.fills.some(f=>f.imageHash==h)).forEach(n=>n.remove())}catch(e){}}return r`;

// pack('kit'|'screens'|..., payload) -> {pngPath, hash, loader(hash)}. The hash is the file's
// SHA-1, which is what Figma returns as imageHash for these bytes.
export function pack(kind, payload, lib) {
  const bytes = pngBytes(kind, payload, lib);
  const hash = createHash('sha1').update(bytes).digest('hex');
  const pngPath = join(tmpdir(), `pointer-figma-${hash.slice(0, 12)}.png`);
  writeFileSync(pngPath, bytes);
  return { pngPath, hash, loader };
}

// Split a list into batches whose JSON stays under `limit` characters.
export function packBatches(kind, key, items, extra = {}, limit = 50000, lib) {
  const batches = []; let cur = [], size = 0;
  for (const it of items) {
    const n = JSON.stringify(it).length;
    if (cur.length && size + n > limit) { batches.push(cur); cur = []; size = 0; }
    cur.push(it); size += n;
  }
  if (cur.length) batches.push(cur);
  return batches.map((b) => pack(kind, { ...extra, [key]: b }, lib));
}
