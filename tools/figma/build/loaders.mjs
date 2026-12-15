// node loaders.mjs <work> <pageId> [name,name,...]  -> one use_figma body that runs those carriers in order and returns their results.
import { readFileSync } from 'node:fs';
import { join } from 'node:path';
import { loader } from './pack.mjs';
const [work, pageId, names] = process.argv.slice(2);
const plan = JSON.parse(readFileSync(join(work, 'plan.json'), 'utf8'));
const want = names ? names.split(',') : plan.files.map((f) => f.name);
const parts = want.map((n) => plan.files.find((f) => f.name === n)).map((f) => `async()=>{${loader(f.hash, pageId)}}`);
console.log(`const fs=[${parts.join(',')}];const out=[];for(const f of fs)out.push(await f());return out`);
