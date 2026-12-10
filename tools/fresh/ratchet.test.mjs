import { test } from 'node:test';
import assert from 'node:assert/strict';
import { compare, countFiles, loosened } from './ratchet.mjs';

const base = { dart_tests: 10, dart_groups: 2, rules_tests: 5, cycles: 3, skipped_tests: 0, ignore_comments: 1, analyzer_baseline_total: 5,
  feature_to_admin: 1, admin_to_feature: 1, feature_to_feature: 1, non_core_hive_files: 1, script_dart_importers: 1, largest_scc: 3 };

test('ratchet: equal counts pass; a dropped test count and a risen debt count fail', () => {
  assert.deepEqual(compare(base, base).problems, []);
  assert.equal(compare({ ...base, dart_tests: 9 }, base).problems.length, 1);
  assert.equal(compare({ ...base, cycles: 4 }, base).problems.length, 1);
  assert.match(compare({ ...base, cycles: 4 }, base).problems[0], /^ratchet\.toml:1: ratchet cycles is 4, baseline 3/);
});

test('ratchet: improvements pass with a note; allow_removed excuses a drop', () => {
  const r = compare({ ...base, cycles: 2, dart_tests: 12 }, base);
  assert.deepEqual(r.problems, []);
  assert.equal(r.notes.length, 2);
  assert.equal(compare({ ...base, dart_tests: 9 }, base, ['m_terms']).problems.length, 0);
  assert.equal(compare({ ...base, dart_tests: 8 }, base, ['m_terms']).problems.length, 1);
});

test('ratchet: a key without a baseline is a problem', () => {
  const { cycles, ...rest } = base;
  assert.equal(compare(base, rest).problems.length, 1);
});

test('countFiles counts tests, rules tests, skips and ignores, not comments', () => {
  const skip = 'ski' + 'p: true';
  const srcs = new Map([
    ['test/a_test.dart', `group('g', () {\n  test('a', () {});\n  testWidgets('b', (t) async {}, ${skip});\n  // test('c')\n});`],
    ['test/rules/x.test.mjs', "it('a', () => {});\ntest('b', () => {});\nx.test('no')"],
    ['lib/a.dart', '// ignore: foo\n// ignore_for_file: bar\nvar x;'],
  ]);
  const c = countFiles(srcs, [{ count: 2 }, { count: 3 }]);
  assert.deepEqual([c.dart_tests, c.dart_groups, c.rules_tests, c.skipped_tests, c.ignore_comments, c.analyzer_baseline_total], [2, 1, 2, 1, 2, 5]);
});

test('loosened: tightening passes; raising a count, lowering a test count or growing the analyzer baseline fails unless allowed', () => {
  const b = { ratchet: { dart_tests: 10, cycles: 3 }, analyzer: { baseline: [{ file: 'a', rule: 'r', count: 2 }] } };
  const c = (r, a = b.analyzer) => ({ ratchet: { ...b.ratchet, ...r }, analyzer: a });
  assert.deepEqual(loosened(b, b), []);
  assert.deepEqual(loosened(b, c({ dart_tests: 11, cycles: 2 }, { baseline: [] })), []);
  assert.equal(loosened(b, c({ cycles: 4 })).length, 1);
  assert.equal(loosened(b, c({ dart_tests: 9 })).length, 1);
  assert.equal(loosened(b, c({}, { baseline: [{ file: 'a', rule: 'r', count: 3 }] })).length, 1);
  assert.equal(loosened(b, c({}, { baseline: [...b.analyzer.baseline, { file: 'b', rule: 'r', count: 1 }] })).length, 1);
  assert.deepEqual(loosened(b, c({ cycles: 4 }), { allow_loosen: { cycles: 1 } }), []);
  assert.deepEqual(loosened(b, c({ dart_tests: 9 }), { allow_removed: ['x'] }), []);
});

test('countFiles ignores block comments and counts any non-false skip value', () => {
  const sk = 'ski' + 'p';
  const c = countFiles(new Map([
    ['test/a_test.dart', `/* test('x', () {}); */\ntest('a', () {}, ${sk}: 'why');\ntest('b', () {}, ${sk}:\n  true);\ntest('c', () {}, ${sk}: false);\ntest('d', () {}, ${sk}: null);`],
  ]), []);
  assert.deepEqual([c.dart_tests, c.skipped_tests], [4, 2]);
});
