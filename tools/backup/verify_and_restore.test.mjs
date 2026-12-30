// node --test tools/backup/verify_and_restore.test.mjs   (no emulator, no install needed)
import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { mkdtempSync, rmSync, symlinkSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import path from 'node:path';
import { after, test } from 'node:test';
import { fileURLToPath } from 'node:url';
import { encode, writeJsonl } from '../prod_mirror/lib.mjs';
import { inspect, restore } from './verify_and_restore.mjs';

const TOOL = fileURLToPath(new URL('./verify_and_restore.mjs', import.meta.url));
const FIXTURE = fileURLToPath(new URL('../prod_mirror/fixtures/export', import.meta.url));
const tmp = mkdtempSync(path.join(tmpdir(), 'backup-test-'));
after(() => rmSync(tmp, { recursive: true, force: true }));

let n = 0;
const newDir = () => path.join(tmp, `e${n++}`);
/** An export directory holding [rows]. */
function exported(rows, manifest, state) {
  const dir = newDir();
  writeJsonl(path.join(dir, 'docs.jsonl'), rows);
  if (manifest) writeFileSync(path.join(dir, 'manifest.json'), JSON.stringify(manifest));
  if (state !== undefined) writeFileSync(path.join(dir, 'state.json'), JSON.stringify(state));
  return dir;
}
const docs = (collection, count) => Array.from({ length: count }, (_, i) => ({ path: `${collection}/d${i}`, data: { i } }));
function cli(args, env = {}) {
  const { FIRESTORE_EMULATOR_HOST: _, ...clean } = process.env;
  const r = spawnSync(process.execPath, [TOOL, ...args], { encoding: 'utf8', env: { ...clean, ...env } });
  return { code: r.status, out: r.stdout + r.stderr };
}

test('verify: a real export passes and is counted per collection', () => {
  const r = cli(['verify', FIXTURE]);
  assert.equal(r.code, 0, r.out);
  assert.match(r.out, /ok: \d+ documents in \d+ collections/);
  const dir = exported([...docs('users', 3), ...docs('users', 1), ...docs('reviews/X/entries', 2), ...docs('reviews/Y/entries', 1)]);
  assert.deepEqual([...inspect(dir).counts], [['users', 3], ['reviews/entries', 3]]); // the repeated users/d0 counts once
});

test('verify: every tag the exporter writes is accepted', () => {
  class Timestamp { seconds = 1759700000; nanoseconds = 5; }
  class GeoPoint { latitude = 15.4; longitude = 73.9; }
  class DocumentReference { path = 'users/u1'; }
  const data = encode({
    at: new Timestamp(), geo: new GeoPoint(), ref: new DocumentReference(), raw: Buffer.from('hi'), none: Buffer.alloc(0),
    nan: NaN, wrapped: { __t: 'mine', at: [new Timestamp()] }, nil: null, list: [1, { a: 'b' }],
  });
  assert.deepEqual(inspect(exported([{ path: 'a/b', data }, { path: 'a/c', data: encode({ __t: 'x' }) }])).errors, []);
});

test('verify: corrupt, empty and missing exports fail', () => {
  const corrupt = exported(docs('users', 2));
  writeFileSync(path.join(corrupt, 'docs.jsonl'), '{"path":"users/a","data":{}}\n{"path":"users/secret@x.y","da');
  const r = cli(['verify', corrupt]);
  assert.equal(r.code, 1);
  assert.match(r.out, /docs\.jsonl:2: not valid JSON/);
  assert.doesNotMatch(r.out, /secret/); // ids can be addresses
  writeFileSync(path.join(corrupt, 'docs.jsonl'), Buffer.from([...Buffer.from('{"path":"users/a","data":{"x":"'), 0xff, ...Buffer.from('"}}')]));
  assert.match(inspect(corrupt).errors[0], /unreadable/);
  assert.equal(cli(['verify', exported([])]).code, 1);
  assert.equal(cli(['verify', newDir()]).code, 1);
  assert.equal(cli(['verify']).code, 2);
});

test('verify: missing fields and invalid tags fail', () => {
  const ts = { __t: 'ts', s: 1, n: 0 };
  const bad = [
    { data: {} }, { path: 'users', data: {} }, { path: 'users//x/y', data: {} }, { path: 'a/b' }, { path: 'a/b', data: [] }, null,
    { path: 'a/b', data: ts },
    ...[{ __t: 'date', v: 1 }, { __t: 'toString' }, { __t: 1 }, { __t: 'ts', s: '1', n: 0 }, { __t: 'ts', s: 1 }, { __t: 'geo', lat: 91, lng: 0 },
      { __t: 'ref', path: 'users' }, { __t: 'bytes', b64: '***' }, { __t: 'num', v: '1' }, { __t: 'map', v: {} },
      { __t: 'map', v: { __t: 'x', deep: { __t: 'nope' } } },
      { __t: 'map', v: { __t: 'x' }, extra: { __t: 'nope' } }, { ...ts, extra: 1 }, { __t: 'geo', lat: 1, lng: 1, extra: 1 },
      { __t: 'ref', path: 'users/u1', extra: 1 }, { __t: 'bytes', b64: '', extra: 1 }, { __t: 'num', v: 'NaN', extra: 1 }].map((x) => ({ path: 'a/b', data: { list: [{ x }] } })),
  ];
  for (const row of bad) assert.equal(inspect(exported([row])).errors.length, 1, JSON.stringify(row));
});

test('verify: an unfinished or truncated export fails', () => {
  const units = { users: { status: 'done', docs: 3 } };
  assert.deepEqual(inspect(exported(docs('users', 3), { units, complete: true })).errors, []);
  assert.match(inspect(exported(docs('users', 3), { units, complete: false })).errors[0], /did not finish/);
  assert.match(inspect(exported(docs('users', 2), { units, complete: true })).errors[0], /3 documents were exported, 2 are here/);
  // A subcollection sharing a top-level name: the exporter reads those documents in both units.
  const twice = { users: { docs: 3 }, 'group:users': { docs: 3 } };
  assert.deepEqual(inspect(exported([...docs('users', 3), ...docs('users', 3)], { units: twice, complete: true })).errors, []);
  // Three lines, but one is a repeat and users/d2 is gone.
  const repeated = [...docs('users', 2), ...docs('users', 1)];
  assert.match(inspect(exported(repeated, { units, complete: true })).errors[0], /3 documents were exported, 2 are here/);
  assert.match(inspect(exported(repeated, undefined, { queue: [], docs: 3 })).errors[0], /3 documents were exported, 2 are here/);
});

test('verify: state.json of a resumable export must show a drained queue and every document', () => {
  const state = { queue: [], done: ['users'], reads: 3, docs: 3, after: null };
  const errors = (s, count = 3) => inspect(exported(docs('users', count), undefined, s)).errors;
  assert.deepEqual(errors(state), []);
  assert.deepEqual(errors({ ...state, queue: ['reviews'] }), ['state.json: the export did not finish (its queue is not empty)']);
  assert.deepEqual(errors(state, 2), ['state.json: 3 documents were exported, 2 are here']);
  for (const s of [null, [], 'x']) assert.deepEqual(errors(s), ['state.json: not a valid JSON object']);
  const dir = exported(docs('users', 3));
  writeFileSync(path.join(dir, 'state.json'), '{"queue":[');
  const r = cli(['verify', dir]);
  assert.equal(r.code, 1);
  assert.match(r.out, /state\.json: not a valid JSON object/);
});

test('diff: growth and a drop of up to 20% pass', () => {
  const base = exported([...docs('users', 10), ...docs('heads', 1)]);
  assert.equal(cli(['diff', base, exported([...docs('users', 8), ...docs('heads', 1)])]).code, 0);
  assert.equal(cli(['diff', base, exported([...docs('users', 12), ...docs('heads', 1), ...docs('new', 1)])]).code, 0);
});

test('diff: a missing collection or a larger drop is refused unless --allow-drop', () => {
  const base = exported([...docs('users', 10), ...docs('reviews/X/entries', 2)]);
  for (const [cand, why] of [
    [exported(docs('users', 10)), /reviews\/entries: missing \(was 2\)/],
    [exported([...docs('users', 7), ...docs('reviews/X/entries', 2)]), /users: 10 -> 7, a drop/],
  ]) {
    const r = cli(['diff', base, cand]);
    assert.equal(r.code, 1);
    assert.match(r.out, why);
    assert.equal(cli(['diff', base, cand, '--allow-drop']).code, 0);
  }
  assert.equal(cli(['diff', base, exported([]), '--allow-drop']).code, 1); // an invalid export is never accepted
});

test('restore: refuses anything but a local emulator and a demo- project, before it reads or runs anything', () => {
  const host = '127.0.0.1:8085';
  const never = () => assert.fail('the loader ran');
  for (const [env, project, why] of [
    [{}, 'demo-x', /FIRESTORE_EMULATOR_HOST is not set/],
    [{ FIRESTORE_EMULATOR_HOST: '' }, 'demo-x', /FIRESTORE_EMULATOR_HOST is not set/],
    [{ FIRESTORE_EMULATOR_HOST: 'firestore.googleapis.com:443' }, 'demo-x', /not a local/],
    [{ FIRESTORE_EMULATOR_HOST: 'localhost:1@example.com:80' }, 'demo-x', /not a local/],
    [{ FIRESTORE_EMULATOR_HOST: host }, 'my-prod', /must start with demo-/],
    [{ FIRESTORE_EMULATOR_HOST: host }, 'x-demo-y', /must start with demo-/],
    [{ FIRESTORE_EMULATOR_HOST: host }, undefined, /must start with demo-/],
  ]) {
    assert.throws(() => restore('/does/not/exist', project, { env, run: never }), why);
    const r = cli(['restore', FIXTURE, ...(project ? ['--project', project] : [])], env);
    assert.equal(r.code, 1);
    assert.match(r.out, why);
  }
});

test('restore: a valid export goes to the emulator loader, an invalid one does not', () => {
  const env = { FIRESTORE_EMULATOR_HOST: 'localhost:8085' };
  let got;
  assert.equal(restore(FIXTURE, 'demo-x', { env, run: (args, e) => { got = [args, e]; return 3; } }), 3); // its exit code comes back
  assert.deepEqual(got, [['--in', FIXTURE, '--project', 'demo-x', '--no-auth'], env]);
  assert.throws(() => restore(exported([]), 'demo-x', { env, run: () => assert.fail('the loader ran') }), /INVALID/);
});

test('runs when called through a symlinked path', () => {
  const link = path.join(tmp, 'link.mjs');
  symlinkSync(TOOL, link);
  assert.equal(spawnSync(process.execPath, [link, 'verify', newDir()]).status, 1);
});
