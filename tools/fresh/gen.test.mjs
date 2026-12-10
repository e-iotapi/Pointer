import { test } from 'node:test';
import assert from 'node:assert/strict';
import { fill, sameKeys, definesIn, capsIn, uncoveredRoutes, workflowProblems, boxNames } from './gen.mjs';

test('fill rewrites a stale block and leaves a fresh one; unknown names are problems', () => {
  const gens = { a: () => 'NEW' };
  const probs = [];
  const stale = 'x\n<!-- gen:a -->\nOLD\n<!-- /gen:a -->\ny';
  assert.equal(fill(stale, gens, probs), 'x\n<!-- gen:a -->\nNEW\n<!-- /gen:a -->\ny');
  const fresh = 'x\n<!-- gen:a -->\nNEW\n<!-- /gen:a -->\ny';
  assert.equal(fill(fresh, gens, probs), fresh);
  assert.equal(probs.length, 0);
  fill('<!-- gen:zzz -->\n1\n<!-- /gen:zzz -->', gens, probs, 'f.md');
  assert.deepEqual(probs, ['f.md:1: no generator for gen:zzz']);
});

test('sameKeys flags both directions', () => {
  assert.equal(sameKeys('w', ['a', 'b'], ['a', 'b']).length, 0);
  assert.equal(sameKeys('w', ['a', 'b'], ['a']).length, 1);
  assert.equal(sameKeys('w', ['a', 'b'], ['a'], true).length, 0);
  assert.equal(sameKeys('w', ['a'], ['a', 'c'], true).length, 1);
  assert.equal(sameKeys('w', ['a'], ['a', 'c']).length, 1);
});

test('definesIn reads types and defaults across lines', () => {
  const src = "const a = String.fromEnvironment('POINTER_A');\nconst b = bool.fromEnvironment('POINTER_B');\nconst c = String.fromEnvironment(\n  'POINTER_C',\n  defaultValue: 'x',\n);";
  assert.deepEqual(definesIn([src]).map((d) => [d.name, d.type, d.def]), [['POINTER_A', 'String', null], ['POINTER_B', 'bool', null], ['POINTER_C', 'String', 'x']]);
});

test('capsIn reads the enum cells and reach', () => {
  const src = "enum Capability {\n  one('One', '✓', '—', '—', '—', CapReach.dept),\n  two(\n    'Two',\n    '✓',\n    '✓ own campus',\n    '—',\n    '—',\n    CapReach.campus,\n  ),\n}\n";
  assert.deepEqual(capsIn(src).map((c) => [c.key, c.admin, c.reach]), [['one', '—', 'dept'], ['two', '✓ own campus', 'campus']]);
});

test('routes: a route literal missing from the annotations is rejected', () => {
  const inv = { routes: [{ path: 'stats' }, { path: ':id' }, { path: '?x' }] };
  const rows = [{ paths: '`/stats`, `/more/resources/:id`' }];
  assert.deepEqual(uncoveredRoutes(inv, rows), []);
  assert.deepEqual(uncoveredRoutes({ routes: [...inv.routes, { path: 'newpage' }] }, rows), ['newpage']);
});

test('workflows: missing annotation or trigger it does not mention is rejected', () => {
  const inv = { workflows: [{ file: '.github/workflows/a.yml', triggers: ['push', 'push:pointer-dev', 'workflow_dispatch'] }] };
  assert.deepEqual(workflowProblems(inv, { 'a.yml': { trigger: 'push to `pointer-dev`; manual' } }), []);
  assert.equal(workflowProblems(inv, { 'a.yml': { trigger: 'push to `master`' } }).length, 2);
  assert.equal(workflowProblems(inv, {}).length, 1);
});

test('boxNames resolves identifiers through top-level consts', () => {
  const inv = { hive_boxes: [{ name: 'a' }, { name: '?devName' }, { name: '?n' }] };
  assert.deepEqual([...boxNames(inv, ["const devName = 'deviceBox';\n  final n = 'junk';"])].sort(), ['a', 'deviceBox']);
});
