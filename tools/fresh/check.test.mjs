import { test } from 'node:test';
import assert from 'node:assert/strict';
import { refsIn, commentsOf, danglingIn, coversProblems, sizeProblems, coChangeProblems, unaffectedTopics, debtProblems, routeCochange } from './check.mjs';
import { coversOf, matches } from './common.mjs';

const none = () => [];

test('refs: bad path in markdown is reported with its line, good one is not', () => {
  const files = new Map([['a.md', 'ok `lib/real.dart`\nbad `lib/gone.dart:12`\n']]);
  const d = danglingIn(files, ['lib/real.dart'], none);
  assert.deepEqual(d.map((r) => [r.line, r.ref]), [[2, 'lib/gone.dart']]);
});

test('refs: code comments are scanned, code strings are not', () => {
  const src = "const a = 'lib/str.dart';\n// see lib/gone.dart\n";
  assert.deepEqual(commentsOf('lib/x.dart', src), [{ line: 2, text: ' see lib/gone.dart' }]);
  const d = danglingIn(new Map([['lib/x.dart', src]]), ['lib/x.dart'], none);
  assert.deepEqual(d.map((r) => [r.line, r.ref]), [[2, 'lib/gone.dart']]);
  assert.equal(commentsOf('a.py', 'x = 1  # tools/y/z.py\n')[0].line, 1);
});

test('refs: github blob URL resolves to its path, root files included', () => {
  const u = 'https://github.com/e-iotapi/Pointer/blob/pointer-dev/AGENTS.md and https://github.com/e-iotapi/Pointer/blob/pointer-dev/docs/nope.md';
  assert.deepEqual(refsIn(u).map((r) => r.ref), ['AGENTS.md', 'docs/nope.md']);
  const d = danglingIn(new Map([['README.md', u]]), ['AGENTS.md'], none);
  assert.deepEqual(d.map((r) => r.ref), ['docs/nope.md']);
});

test('refs: ignored paths, dirs, build/ and graphify-out/ are fine', () => {
  const files = new Map([['a.md', 'x lib/ign.dart, `tools/state/`, y'], ['build/b.md', 'lib/gone.dart'], ['graphify-out/c.md', 'lib/gone.dart']]);
  const d = danglingIn(files, ['tools/state/config.py'], (c) => c.filter((r) => r === 'lib/ign.dart'));
  assert.deepEqual(d, []);
});

test('covers: missing front matter and dead globs are rejected', () => {
  assert.deepEqual(coversOf('---\ncovers: [lib/**, a.md]\n---\n# t'), ['lib/**', 'a.md']);
  assert.deepEqual(coversOf('---\ncovers:\n  - lib/**\n---\n'), ['lib/**']);
  assert.equal(coversOf('# t'), null);
  const t = [{ file: 'docs/topics/a.md', covers: null }, { file: 'docs/topics/b.md', covers: ['lib/**', 'nope/**'] }];
  const p = coversProblems(t, ['lib/x.dart']);
  assert.equal(p.length, 2);
  assert.match(p[0], /^docs\/topics\/a\.md:1: no covers/);
  assert.match(p[1], /nope\/\*\*/);
  assert.deepEqual(coversProblems([{ file: 'f.md', covers: ['lib/**'] }], ['lib/x.dart']), []);
});

test('size caps', () => {
  const caps = { 'AGENTS.md': 3, 'docs/topics/*': 2 };
  assert.equal(sizeProblems(new Map([['AGENTS.md', 'a\nb\nc\nd\n']]), caps).length, 1);
  assert.equal(sizeProblems(new Map([['AGENTS.md', 'a\nb\nc\n'], ['docs/topics/x.md', 'a\nb\n'], ['other.md', 'a\nb\nc\nd\ne\n']]), caps).length, 0);
  assert.match(sizeProblems(new Map([['docs/topics/x.md', 'a\nb\nc\n']]), caps)[0], /^docs\/topics\/x\.md:3: 3 lines, cap is 2/);
});

test('co-change: covered change without topic is rejected; topic change or a naming Docs-Unaffected passes', () => {
  const topics = [{ file: 'docs/topics/03_t.md', covers: ['lib/core/**'] }];
  assert.equal(coChangeProblems(['lib/core/a.dart'], topics, 'fix').length, 1);
  assert.equal(coChangeProblems(['lib/other.dart'], topics, 'fix').length, 0);
  assert.equal(coChangeProblems(['lib/core/a.dart', 'docs/topics/03_t.md'], topics, 'fix').length, 0);
  for (const id of ['03', '03_t.md', 'docs/topics/03_t.md']) assert.equal(coChangeProblems(['lib/core/a.dart'], topics, `fix\n\nDocs-Unaffected: ${id} pure refactor, no behaviour`).length, 0);
  assert.equal(coChangeProblems(['lib/core/a.dart'], topics, 'Docs-Unaffected: 03 short').length, 1);
  assert.equal(coChangeProblems(['lib/core/a.dart'], topics, 'Docs-Unaffected: pure refactor, no behaviour').length, 1);
});

test('co-change: a trailer excuses only the topic it names, so the other topics still fail', () => {
  const topics = [{ file: 'docs/topics/03_a.md', covers: ['lib/core/**'] }, { file: 'docs/topics/05_b.md', covers: ['lib/features/**'] }];
  const changed = ['lib/core/a.dart', 'lib/features/b.dart'];
  const p = coChangeProblems(changed, topics, 'x\n\nDocs-Unaffected: 03 pure refactor, no behaviour');
  assert.equal(p.length, 1);
  assert.match(p[0], /^docs\/topics\/05_b\.md:1:/);
  assert.equal(coChangeProblems(changed, topics, 'Docs-Unaffected: 03,05 pure refactor, no behaviour').length, 0);
  assert.equal(coChangeProblems(changed, topics, 'a\n\nDocs-Unaffected: 03 pure refactor, no behaviour\n---\nDocs-Unaffected: 05 only comments changed').length, 0);
  assert.deepEqual([...unaffectedTopics('Docs-Unaffected: 09 nothing here at all', topics.map((t) => t.file))], []);
});

test('comments of .githooks files and toml files are scanned', () => {
  assert.deepEqual(commentsOf('.githooks/pre-push', 'x\n# hi there').map((c) => c.text), [' hi there']);
  assert.deepEqual(commentsOf('ratchet.toml', 'a = 1 # note').map((c) => c.text), [' note']);
});

test('debt tags must exist in debts.toml', () => {
  const docs = new Map([['d.md', 'a (debt: UI-09) b\nc (debt: NOPE-1) (debt: ID)\n(debt: UI-09, X-2)']]);
  const p = debtProblems(docs, ['UI-09']);
  assert.deepEqual(p, ['d.md:2: unknown debt id NOPE-1', 'd.md:3: unknown debt id X-2']);
});

test('glob matching', () => {
  assert.ok(matches(['lib/**'], 'lib/a/b.dart'));
  assert.ok(matches(['docs/topics/*'], 'docs/topics/x.md'));
  assert.ok(!matches(['docs/topics/*'], 'docs/topics/a/x.md'));
  assert.ok(matches(['lib/firebase_options*.dart'], 'lib/firebase_options.dart'));
});

test('--warn-cochange turns co-change problems into warnings', () => {
  assert.deepEqual(routeCochange(['x'], true), { warnings: ['warning: x'], blocking: [] });
  assert.deepEqual(routeCochange(['x'], false), { warnings: [], blocking: ['x'] });
});

test('covers: an empty list is rejected', () => {
  assert.match(coversProblems([{ file: 'docs/topics/a.md', covers: [] }], ['lib/x.dart'])[0], /covers: is empty/);
});
