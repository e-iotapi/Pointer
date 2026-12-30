#!/usr/bin/env node
// Checks, compares and restores a Firestore export: <dir>/docs.jsonl, the format in tools/prod_mirror/README.md.
//
//   node tools/backup/verify_and_restore.mjs verify <dir>
//   node tools/backup/verify_and_restore.mjs diff <baseline dir> <candidate dir> [--allow-drop]
//   FIRESTORE_EMULATOR_HOST=127.0.0.1:8085 \
//     node tools/backup/verify_and_restore.mjs restore <dir> --project demo-<name>
//
// Exit codes: 0 ok, 1 refused or invalid, 2 usage. Restore writes to a local emulator only, and
// wipes that project's emulator data first. Messages name files, lines and collections, never
// document ids or values (ids can be email addresses).
import { spawnSync } from 'node:child_process';
import { existsSync, readFileSync, realpathSync } from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { docFiles, parseArgs, readAuth } from '../prod_mirror/lib.mjs';

const LOADER = fileURLToPath(new URL('../prod_mirror/load.mjs', import.meta.url));

const isMap = (v) => v !== null && typeof v === 'object' && !Array.isArray(v);
const isDocPath = (p) => typeof p === 'string' && p.split('/').length % 2 === 0 && p.split('/').every(Boolean);
const within = (v, max) => typeof v === 'number' && Math.abs(v) <= max;

// The tags encode() in tools/prod_mirror/lib.mjs writes, and the only keys each one has.
const TAG_KEYS = { ts: ['s', 'n'], geo: ['lat', 'lng'], ref: ['path'], bytes: ['b64'], num: ['v'], map: ['v'] };
const TAGS = {
  ts: (v) => Number.isInteger(v.s) && Number.isInteger(v.n) && v.n >= 0 && v.n < 1e9,
  geo: (v) => within(v.lat, 90) && within(v.lng, 180),
  ref: (v) => isDocPath(v.path),
  bytes: (v) => typeof v.b64 === 'string' && Buffer.from(v.b64, 'base64').toString('base64') === v.b64,
  num: (v) => ['NaN', 'Infinity', '-Infinity'].includes(v.v),
  map: (v) => isMap(v.v) && '__t' in v.v,
};

/** Whether every type tag inside [v] is known and complete. */
function tagsOk(v) {
  if (v === null || typeof v !== 'object') return true;
  if ('__t' in v) {
    if (!Object.hasOwn(TAGS, v.__t) || !TAGS[v.__t](v)) return false;
    if (!Object.keys(v).every((k) => k === '__t' || TAG_KEYS[v.__t].includes(k))) return false; // decode() would drop it
    if (v.__t !== 'map') return true;
    v = v.v; // the wrapped map's own __t is plain data
  }
  return Object.values(v).every(tagsOk);
}

/** `reviews/x/entries/y` -> `reviews/entries`. */
const collectionOf = (p) => p.split('/').filter((_, i) => i % 2 === 0).join('/');

/** Reads a whole export: {counts: Map collection -> documents, errors}. */
export function inspect(dir) {
  const counts = new Map(), errors = [], seen = new Set();
  let rows = 0;
  let files = [];
  try { files = docFiles(dir); } catch (e) { errors.push(e.message); }
  for (const f of files) {
    const at = path.relative(dir, f);
    let text;
    try { text = new TextDecoder('utf-8', { fatal: true, ignoreBOM: true }).decode(readFileSync(f)); } catch (e) {
      errors.push(`${at}: unreadable (${e.code ?? e.name})`);
      continue;
    }
    text.split('\n').forEach((line, i) => {
      if (!line) return;
      rows++;
      const bad = (what) => errors.push(`${at}:${i + 1}: ${what}`);
      let r;
      try { r = JSON.parse(line); } catch { return bad('not valid JSON'); }
      if (!isMap(r) || !isDocPath(r.path)) return bad('"path" is missing or is not a document path');
      if (!isMap(r.data)) return bad('"data" is missing or is not a map');
      if (('__t' in r.data && r.data.__t !== 'map') || !tagsOk(r.data)) return bad('unknown or malformed type tag');
      if (seen.has(r.path)) return; // a resumed export may repeat a document; the loader keeps one
      seen.add(r.path);
      counts.set(collectionOf(r.path), (counts.get(collectionOf(r.path)) ?? 0) + 1);
    });
  }
  if (files.length && !rows) errors.push('the export holds no documents');
  // export.mjs records its progress here, so a stopped or truncated export shows.
  const manifest = path.join(dir, 'manifest.json');
  try {
    if (existsSync(manifest)) {
      const m = JSON.parse(readFileSync(manifest, 'utf8'));
      const units = m.units ?? {};
      // `group:X` also reads a top-level X, so an X unit beside it holds the same documents.
      const expected = Object.entries(units).reduce((s, [id, u]) => s + (`group:${id}` in units ? 0 : u.docs ?? 0), 0);
      if (m.complete === false) errors.push('manifest.json: the export did not finish (run it again with --resume)');
      if (seen.size < expected) errors.push(`manifest.json: ${expected} documents were exported, ${seen.size} are here`);
    }
  } catch { errors.push('manifest.json: not valid JSON'); }
  // Another resumable export keeps {queue, done, reads, docs, after} here instead.
  const state = path.join(dir, 'state.json');
  if (existsSync(state)) {
    let s;
    try { s = JSON.parse(readFileSync(state, 'utf8')); } catch { /* reported below */ }
    if (!isMap(s)) errors.push('state.json: not a valid JSON object');
    else {
      if (Array.isArray(s.queue) && s.queue.length > 0) errors.push('state.json: the export did not finish (its queue is not empty)');
      if (Number.isFinite(s.docs) && seen.size < s.docs) errors.push(`state.json: ${s.docs} documents were exported, ${seen.size} are here`);
    }
  }
  try { readAuth(dir); } catch { errors.push('auth.json: not a valid user list'); }
  return { counts, errors };
}

/** Refusals for replacing [base] with [cand], both collection -> documents. */
export function compare(base, cand) {
  const out = [];
  for (const [c, was] of base) {
    const now = cand.get(c) ?? 0;
    if (!now) out.push(`${c}: missing (was ${was})`);
    else if ((was - now) * 5 > was) out.push(`${c}: ${was} -> ${now}, a drop of more than 20%`);
  }
  return out;
}

/** Throws unless the target can only be a local emulator. Touches no network and no file. */
export function assertEmulator(project, env = process.env) {
  const host = env.FIRESTORE_EMULATOR_HOST;
  if (!host) throw new Error('REFUSED: FIRESTORE_EMULATOR_HOST is not set. Restore writes to a Firestore emulator only.');
  if (!/^(localhost|127\.0\.0\.1|\[::1\]):\d+$/.test(host)) throw new Error('REFUSED: FIRESTORE_EMULATOR_HOST is not a local host:port.');
  if (!/^demo-[a-z0-9-]+$/.test(project ?? '')) throw new Error('REFUSED: --project must start with demo- (an emulator-only project id).');
}

const runLoader = (args, env) => spawnSync(process.execPath, [LOADER, ...args], { stdio: 'inherit', env }).status ?? 1;

function mustBeValid(dir) {
  const { counts, errors } = inspect(dir);
  if (errors.length) {
    const more = errors.length > 20 ? `\n  and ${errors.length - 20} more` : '';
    throw new Error(`INVALID export ${dir}:\n  ${errors.slice(0, 20).join('\n  ')}${more}`);
  }
  return counts;
}

/** Restores [dir] into the emulator project; returns the loader's exit code. */
export function restore(dir, project, { env = process.env, run = runLoader } = {}) {
  assertEmulator(project, env);
  mustBeValid(dir);
  return run(['--in', path.resolve(dir), '--project', project, '--no-auth'], env);
}

function main(argv) {
  const a = parseArgs(argv, ['allow-drop']);
  const [cmd, ...dirs] = a._;
  if (cmd === 'verify' && dirs.length === 1) {
    const counts = mustBeValid(dirs[0]);
    for (const [c, n] of [...counts].sort()) console.log(`${String(n).padStart(8)}  ${c}`);
    console.log(`ok: ${[...counts.values()].reduce((s, n) => s + n, 0)} documents in ${counts.size} collections`);
    return 0;
  }
  if (cmd === 'diff' && dirs.length === 2) {
    const [base, cand] = dirs.map(mustBeValid);
    for (const c of [...new Set([...base.keys(), ...cand.keys()])].sort()) console.log(`${c}: ${base.get(c) ?? 0} -> ${cand.get(c) ?? 0}`);
    const drops = compare(base, cand);
    if (drops.length && !a['allow-drop']) throw new Error(`REFUSED (--allow-drop accepts this):\n  ${drops.join('\n  ')}`);
    console.log(drops.length ? `ok: --allow-drop accepted ${drops.length} drop(s)` : 'ok: no collection missing or down more than 20%');
    return 0;
  }
  if (cmd === 'restore' && dirs.length === 1) return restore(dirs[0], a.project);
  console.error('usage: verify <dir> | diff <baseline> <candidate> [--allow-drop] | restore <dir> --project demo-<name>');
  return 2;
}

// realpath: through a symlinked path (macOS /tmp) a plain comparison would skip main and exit 0.
if (process.argv[1] && realpathSync(process.argv[1]) === fileURLToPath(import.meta.url)) {
  try { process.exitCode = main(process.argv.slice(2)); } catch (e) {
    console.error(e.message);
    process.exitCode = 1;
  }
}
