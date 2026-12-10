import { test } from 'node:test';
import assert from 'node:assert/strict';
import { implicitDeps, sccs, resolveImport, parseImports, extractRefs, filterDangling, layerOf } from './inventory.mjs';

test('sccs finds a cycle and ignores acyclic nodes', () => {
  const g = new Map([['a', ['b']], ['b', ['c']], ['c', ['a', 'd']], ['d', []], ['e', ['d']]]);
  assert.deepEqual(sccs(g), [['a', 'b', 'c']]);
});

test('sccs: self-free DAG has none', () => {
  assert.deepEqual(sccs(new Map([['a', ['b']], ['b', []]])), []);
});

test('resolveImport handles package:, relative and part', () => {
  const known = new Set(['lib/core/a.dart', 'lib/app/router.dart', 'lib/app/router.g.dart']);
  assert.equal(resolveImport('lib/app/router.dart', 'package:cgpa_calculator/core/a.dart', known), 'lib/core/a.dart');
  assert.equal(resolveImport('lib/app/router.dart', '../core/a.dart', known), 'lib/core/a.dart');
  assert.equal(resolveImport('lib/app/router.dart', 'router.g.dart', known), 'lib/app/router.g.dart');
  assert.equal(resolveImport('lib/app/router.dart', 'package:flutter/material.dart', known), null);
  const src = "import 'package:cgpa_calculator/core/a.dart';\npart 'router.g.dart';\npart of 'x.dart';\n";
  assert.deepEqual(parseImports('lib/app/router.dart', src, known), ['lib/app/router.g.dart', 'lib/core/a.dart']);
});

test('layerOf', () => {
  assert.equal(layerOf('lib/sync.dart'), 'legacy');
  assert.equal(layerOf('lib/features/gpa/x.dart'), 'feature:gpa');
  assert.equal(layerOf('lib/core/x.dart'), 'core');
});

test('extractRefs strips punctuation, skips placeholders and globs', () => {
  const refs = extractRefs('See `lib/core/a.dart`, and (tools/qa/run.sh). Also lib/x.dart and lib/*.dart and lib/core/b.dart:42.');
  assert.deepEqual(refs, ['lib/core/a.dart', 'lib/core/b.dart', 'tools/qa/run.sh']);
});

test('filterDangling keeps only missing, non-ignored paths', () => {
  const out = filterDangling(['lib/a.dart', 'lib/gone.dart', 'build/x', 'lib/ign.dart', 'lib/dir/'],
    new Set(['lib/a.dart']), new Set(['lib/dir']), new Set(['lib/ign.dart']));
  assert.deepEqual(out, ['lib/gone.dart', 'build/x']);
});

test('sccs: 5-cycle with a chord and a tail is one component', () => {
  const g = new Map([['a', ['b']], ['b', ['c']], ['c', ['d', 'e']], ['d', ['e', 'z']], ['e', ['a']], ['z', []]]);
  assert.deepEqual(sccs(g), [['a', 'b', 'c', 'd', 'e']]);
});

test('sccs: two cycles sharing a node merge into one', () => {
  const g = new Map([['a', ['b']], ['b', ['a', 'c']], ['c', ['b']]]);
  assert.deepEqual(sccs(g), [['a', 'b', 'c']]);
});

test('implicitDeps: js import, dynamic import, python sibling, package.json script', () => {
  const known = new Set(['t/a.mjs', 't/b.mjs', 't/rules.py', 't/x.py', 't/cfg.mjs']);
  assert.deepEqual([...implicitDeps('t/x.mjs', "import a from './a.mjs'; await import('./b.mjs')", known)].sort(), ['t/a.mjs', 't/b.mjs']);
  assert.deepEqual([...implicitDeps('t/x.py', 'from rules import y\nimport os', known)], ['t/rules.py']);
  assert.deepEqual([...implicitDeps('t/package.json', '{"scripts":{"t":"pw --config=cfg.mjs"}}', known)], ['t/cfg.mjs']);
});
