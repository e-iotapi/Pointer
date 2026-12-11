// Builds firestore.rules from firestore/rules/NN_<domain>.rules (see docs/topics/03_roles_and_rules.md).
//   node tools/rules/build.mjs          write firestore.rules
//   node tools/rules/build.mjs --check  compare only; exit 1 on drift
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const root = fileURLToPath(new URL('../..', import.meta.url));
const dir = path.join(root, 'firestore', 'rules');
const out = path.join(root, 'firestore.rules');
const fail = (msg) => { console.error(msg); process.exit(2); };

const args = process.argv.slice(2);
if (args.length > 1 || (args.length === 1 && args[0] !== '--check')) fail('usage: node tools/rules/build.mjs [--check]');
const check = args[0] === '--check';

const names = fs.readdirSync(dir).sort();
if (!names.length) fail('no parts in firestore/rules');
names.forEach((n, i) => {
  if (!/^[0-9]{2}_[a-z0-9_]+\.rules$/.test(n)) fail(`bad part name: ${n}`);
  if (Number(n.slice(0, 2)) !== i + 1) fail(`part prefixes must be unique and contiguous from 01: ${n}`);
});
const parts = names.map((n) => {
  const s = fs.readFileSync(path.join(dir, n), 'utf8');
  if (!s) fail(`empty part: ${n}`);
  if (!s.endsWith('\n')) fail(`part does not end with a newline: ${n}`);
  if (s.includes('\r')) fail(`part contains CR: ${n}`);
  return s;
});
const built = parts.join('');

if (!check) {
  fs.writeFileSync(out, built);
  console.log(`firestore.rules built from ${parts.length} parts`);
} else {
  const cur = fs.existsSync(out) ? fs.readFileSync(out, 'utf8') : '';
  if (cur === built) {
    console.log(`firestore.rules is up to date (${parts.length} parts)`);
  } else {
    const a = built.split('\n'), b = cur.split('\n');
    let l = 0;
    while (l < a.length && a[l] === b[l]) l++;
    console.error(`firestore.rules differs from firestore/rules/*.rules (first difference at line ${l + 1}). Run: node tools/rules/build.mjs`);
    process.exit(1);
  }
}
