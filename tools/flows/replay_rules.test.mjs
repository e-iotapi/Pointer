// Tests for tools/flows/replay_rules.mjs (offline: no emulator). Run: node --test tools/flows/replay_rules.test.mjs
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { mkdtempSync, writeFileSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { spawnSync } from 'node:child_process';
import {
  parseJsonl, decodeValue, mapActorEmail, formatMismatch, fieldPathOf, grantExpiries, referencedProfessors,
  dryRun, uidFor, DRY_FV, ROOT,
} from './replay_rules.mjs';

const ACCOUNTS = {
  password: 'x',
  accounts: [
    { key: 'owner', email: 'owner@example.test', name: 'Test Owner', owner: true },
    { key: 'president', email: 'pres@example.test', name: 'Test President', roles: [{ role: 'dept', campus: 'goa', scope: 'ELEC', programme: 'A3' }] },
    { key: 'admin', email: 'admin@example.test', roles: [{ role: 'admin', campus: 'all', scope: 'all' }] },
    { key: 'student_full', email: 'student@example.test', name: 'Test Student' },
  ],
};

const rec = (o = {}) => ({ flow: 'calendar', actor: 'Test Student', actorEmail: 'student@example.test', op: 'set', path: 'users/u1', data: { a: 1 }, merge: false, writes: null, ...o });
const line = (o) => JSON.stringify(rec(o));

// Tagged fakes so each decoded marker is recognisable.
const FV = {
  Timestamp: { fromMillis: (ms) => ({ T: ms }) },
  FieldValue: {
    serverTimestamp: () => 'SERVER_TS',
    increment: (n) => ({ INC: n }),
    deleteField: () => 'DELETE',
    arrayUnion: (...items) => ({ UNION: items }),
    arrayRemove: (...items) => ({ REMOVE: items }),
  },
  GeoPoint: class { constructor(a, b) { this.geo = [a, b]; } },
  docRef: (p) => ({ REF: p }),
};

test('parseJsonl: one record per line, blank lines ignored, line numbers kept', () => {
  const rs = parseJsonl(`${line()}\n\n${line({ op: 'batch', path: null, data: null, writes: [{ op: 'delete', path: 'a/b', data: null }] })}\n`);
  assert.equal(rs.length, 2);
  assert.equal(rs[0].line, 1);
  assert.equal(rs[1].line, 3);
  assert.equal(rs[1].writes[0].op, 'delete');
});

test('parseJsonl: malformed JSON names the line', () => {
  assert.throws(() => parseJsonl(`${line()}\n{not json\n`), /line 2: malformed JSON/);
});

test('parseJsonl: rejects bad records', () => {
  assert.throws(() => parseJsonl(line({ op: 'upsert' })), /line 1: unknown op "upsert"/);
  assert.throws(() => parseJsonl(line({ path: 'users' })), /not a document path/);
  assert.throws(() => parseJsonl(line({ path: 'users//x/y' })), /not a document path/);
  assert.throws(() => parseJsonl(line({ data: null })), /set users\/u1 has no data/);
  assert.throws(() => parseJsonl(line({ op: 'batch', writes: [] })), /batch has no writes/);
  assert.throws(() => parseJsonl('[1]'), /not an object/);
  assert.throws(() => parseJsonl(JSON.stringify({ op: 'set', path: 'a/b', data: {} })), /no flow/);
});

test('decodeValue: every marker type', () => {
  assert.deepEqual(decodeValue({ $ts: 1700000000000 }, FV), { T: 1700000000000 });
  assert.equal(decodeValue({ $op: 'serverTimestamp' }, FV), 'SERVER_TS');
  assert.deepEqual(decodeValue({ $inc: 2 }, FV), { INC: 2 });
  assert.deepEqual(decodeValue({ $inc: -1.5 }, FV), { INC: -1.5 });
  assert.equal(decodeValue({ $del: true }, FV), 'DELETE');
  assert.deepEqual(decodeValue({ $op: 'arrayUnion', items: ['a', { $ts: 5 }] }, FV), { UNION: ['a', { T: 5 }] });
  assert.deepEqual(decodeValue({ $op: 'arrayRemove', items: [1, 2] }, FV), { REMOVE: [1, 2] });
  assert.deepEqual(decodeValue({ $ref: 'courses/CS F372' }, FV), { REF: 'courses/CS F372' });
  assert.deepEqual(decodeValue({ $geo: [15.3, 73.9] }, FV).geo, [15.3, 73.9]);
});

test('decodeValue: scalars, nested maps and arrays', () => {
  for (const v of [null, true, 0, 3.5, 'x']) assert.equal(decodeValue(v, FV), v);
  const got = decodeValue({
    v: { notices: { $inc: 1 }, 'reviews/CS F372': { $inc: 1 } },
    items: { k1: { at: { $op: 'serverTimestamp' }, until: { $ts: 9 }, tags: ['a', { $del: true }] } },
    roles: [{ role: 'dept', until: { $ts: 7 } }],
    empty: {}, list: [],
  }, FV);
  assert.deepEqual(got, {
    v: { notices: { INC: 1 }, 'reviews/CS F372': { INC: 1 } },
    items: { k1: { at: 'SERVER_TS', until: { T: 9 }, tags: ['a', 'DELETE'] } },
    roles: [{ role: 'dept', until: { T: 7 } }],
    empty: {}, list: [],
  });
});

test('decodeValue: a map that only looks like a marker stays a map', () => {
  assert.deepEqual(decodeValue({ $ts: 1, other: 2 }, FV), { $ts: 1, other: 2 });
  assert.deepEqual(decodeValue({ $inc: 1, x: { $inc: 2 } }, FV), { $inc: 1, x: { INC: 2 } });
});

test('decodeValue: unknown values refuse to replay', () => {
  assert.throws(() => decodeValue({ $repr: 'Instance of Foo' }, FV), /cannot replay an unknown value/);
  assert.throws(() => decodeValue({ a: [{ $op: 'minimum', items: [1] }] }, FV), /unknown FieldValue "minimum"/);
  assert.throws(() => decodeValue({ $op: 'arrayUnion' }, FV), /unknown FieldValue "arrayUnion"/);
});

test('fieldPathOf: dotted paths split; an address stays one component', () => {
  assert.deepEqual(fieldPathOf('k'), ['k']);
  assert.deepEqual(fieldPathOf('v.notices'), ['v', 'notices']);
  assert.deepEqual(fieldPathOf('p.student@example.test'), ['p', 'student@example.test']);
  assert.deepEqual(fieldPathOf('a.b.x@mail.example.test'), ['a', 'b', 'x@mail.example.test']);
});

test('mapActorEmail: an exact address takes that account', () => {
  const a = mapActorEmail(rec({ actor: 'Whoever', actorEmail: 'PRES@example.test' }), ACCOUNTS);
  assert.equal(a.via, 'exact');
  assert.equal(a.key, 'president');
  assert.equal(a.email, 'pres@example.test');
  assert.deepEqual(a.roles, ACCOUNTS.accounts[1].roles);
  assert.equal(a.owner, false);
});

test('mapActorEmail: a fake_seed actor maps by role, keeping the recorded address', () => {
  const o = mapActorEmail(rec({ actor: 'Owner One', actorEmail: 'one@example.test' }), ACCOUNTS);
  assert.deepEqual([o.via, o.key, o.email, o.owner, o.name], ['role', 'owner', 'one@example.test', true, 'Owner One']);
  const p = mapActorEmail(rec({ actor: 'Meera Iyer', actorEmail: 'meera@example.test' }), ACCOUNTS);
  assert.deepEqual([p.key, p.roles[0].scope], ['president', 'ELEC']);
  assert.equal(mapActorEmail(rec({ actor: 'Priya Sharma', actorEmail: 'p@example.test' }), ACCOUNTS).key, 'student_full');
});

test('mapActorEmail: an audit entry names the role when the actor is unknown', () => {
  const r = rec({
    actor: 'Somebody New', actorEmail: 'new@example.test', op: 'batch', path: null, data: null,
    writes: [{ op: 'set', path: 'audit/x', data: { actor: { role: 'admin' } } }],
  });
  const a = mapActorEmail(r, ACCOUNTS);
  assert.deepEqual([a.via, a.key, a.roles[0].role], ['role', 'admin', 'admin']);
});

test('mapActorEmail: no match signs in with no roles', () => {
  const a = mapActorEmail(rec({ actor: 'Stranger', actorEmail: 'x@example.test' }), ACCOUNTS);
  assert.deepEqual([a.via, a.key, a.email, a.roles.length, a.owner], ['none', null, 'x@example.test', 0, false]);
  assert.equal(mapActorEmail(rec({ actor: 'Stranger', actorEmail: '' }), ACCOUNTS).email, null);
});

test('mapActorEmail: uid is the journey harness uid', () => {
  assert.equal(uidFor('Priya Sharma'), 'u-priya-sharma');
  assert.equal(mapActorEmail(rec({ actor: 'Priya Sharma' }), ACCOUNTS).uid, 'u-priya-sharma');
});

test('formatMismatch: one RULES_MISMATCH line with the refusing rule lines', () => {
  const s = formatMismatch({
    flow: 'reviews', actor: 'Test Student (student_full)', op: 'batch', path: ['reviews/X/entries/1', 'heads/goa'],
    error: new Error("7 PERMISSION_DENIED: \nevaluation error at L1:2 for 'create' @ L1, false for 'create' @ L1943, false for 'update' @ L1962, false for 'create' @ L1943"),
  });
  assert.match(s, /^RULES_MISMATCH: flow=reviews actor=Test Student \(student_full\) op=batch path=reviews\/X\/entries\/1, heads\/goa :: 7 PERMISSION_DENIED:/);
  assert.match(s, /denied at firestore\.rules L1943 \(create\), L1962 \(update\) /);
  assert.ok(!s.includes('\n'));
  assert.match(formatMismatch({ flow: 'f', actor: 'a', op: 'set', path: 'x/y', error: 'nope' }), /path=x\/y :: nope \(the journey/);
});

test('grantExpiries: a directory entry\'s until is the grant expiry', () => {
  const r = rec({
    actorEmail: 'Pres@example.test', op: 'batch', path: null, data: null,
    writes: [{ op: 'set', path: 'directory/pres@example.test', data: { roles: [{ role: 'dept', scope: 'ELEC', until: { $ts: 42 } }] } }],
  });
  assert.deepEqual(grantExpiries([r], 'pres@example.test'), { 'dept|ELEC': 42 });
  assert.deepEqual(grantExpiries([r], 'other@example.test'), {});
});

test('referencedProfessors: ids from reviews and offerings, with their campus', () => {
  const r = rec({
    op: 'batch', path: null, data: null,
    writes: [
      { op: 'set', path: 'reviews/X/entries/1', data: { campus: 'hyderabad', professorId: 'p1' } },
      { op: 'set', path: 'courses/X/offerings/o', data: { campus: 'goa', professors: ['p2'] } },
      { op: 'set', path: 'courses/X/stats/s', data: { professorId: null } },
      { op: 'set', path: 'reviews/X/campus/goa', data: { r: { a: { professorId: 'p3' } } } },
    ],
  });
  assert.deepEqual(referencedProfessors([r]), { p1: 'hyderabad', p2: 'goa', p3: 'goa' });
});

test('dryRun: decodes every write and maps every actor', () => {
  const text = [
    line({ actor: 'Owner One', actorEmail: 'one@example.test', op: 'batch', path: null, data: null, writes: [
      { op: 'set', path: 'notices/goa', data: { at: { $op: 'serverTimestamp' } }, merge: false },
      { op: 'set', path: 'heads/goa', data: { v: { notices: { $inc: 1 } } }, merge: true },
      { op: 'update', path: 'repIndex/goa', data: { 'p.one@example.test': { a: 1 } }, merge: false },
    ] }),
    line({ op: 'set', mergeFields: ['a.b'] }),
  ].join('\n');
  const s = dryRun(text, ACCOUNTS);
  assert.equal(s.records, 2);
  assert.equal(s.writes, 4);
  assert.deepEqual(s.actors, ['Owner One -> owner (role)', 'Test Student -> student_full (exact)']);
  assert.throws(() => dryRun(line({ data: { x: { $repr: '?' } } }), ACCOUNTS), /line 1 set users\/u1: cannot replay/);
  assert.equal(decodeValue({ $inc: 1 }, DRY_FV).fv, 'increment');
});

test('CLI --dry-run: exit 0 on a good file, 2 on a malformed one, no emulator', () => {
  const dir = mkdtempSync(join(tmpdir(), 'replay-'));
  try {
    const good = join(dir, 'good.jsonl'), bad = join(dir, 'bad.jsonl');
    writeFileSync(good, `${line({ data: { at: { $ts: 1 }, n: { $inc: 1 } } })}\n`);
    writeFileSync(bad, `${line()}\n{oops\n`);
    const run = (f) => spawnSync(process.execPath, ['tools/flows/replay_rules.mjs', '--dry-run', '--in', f], { cwd: ROOT, encoding: 'utf8' });
    const ok = run(good);
    assert.equal(ok.status, 0, ok.stderr);
    assert.match(ok.stdout, /1 records, 1 writes decode cleanly/);
    const ko = run(bad);
    assert.equal(ko.status, 2);
    assert.match(ko.stderr, /line 2: malformed JSON/);
    const missing = run(join(dir, 'none.jsonl'));
    assert.equal(missing.status, 2);
    assert.match(missing.stderr, /not found/);
  } finally {
    rmSync(dir, { recursive: true, force: true });
  }
});
