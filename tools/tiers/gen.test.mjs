import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { compute } from './gen.mjs';

function tree(extra = '') {
  const r = fs.mkdtempSync(path.join(os.tmpdir(), 'tiers-'));
  const w = (f, s) => { fs.mkdirSync(path.dirname(path.join(r, f)), { recursive: true }); fs.writeFileSync(path.join(r, f), s); };
  w('lib/app/routes.dart', `abstract final class Routes {
  static const a = '/a';
  static const b = '/b';
  static const c = '/c';
  static const x = '/x';
}`);
  w('lib/home_page.dart', 'openRoute(context, Routes.a);');
  w('lib/features/a/a_module.dart', `final m = FeatureModule(id: 'a', routes: [GoRoute(path: 'a', builder: (_, _) => P())], bare: {Routes.a: (_, _) => P()});`);
  w('lib/features/a/a_page.dart', 'openRoute(context, Routes.b);');
  w('lib/features/b/b_module.dart', `final m = FeatureModule(id: 'b', routes: [GoRoute(path: 'b', builder: (_, _) => P())]);`);
  w('lib/features/b/b_page.dart', 'openRoute(context, Routes.c);');
  w('lib/features/c/c_module.dart', `final m = FeatureModule(id: 'c', routes: [GoRoute(path: 'c', builder: (_, _) => P())]);`);
  w('lib/features/x/x_module.dart', `final m = FeatureModule(id: 'x', routes: [GoRoute(path: 'x', builder: (_, _) => P())]);`);
  const mods = ['a', 'b', 'c', ...(extra ? ['x'] : [])];
  w('lib/app/features.dart', mods.map((m) => `import 'package:cgpa_calculator/features/${m}/${m}_module.dart';`).join('\n'));
  return r;
}

test('tiers follow taps from Home; c is two taps beyond a', () => {
  const { tiers, unreached } = compute(tree());
  assert.deepEqual(tiers, { a: 1, b: 2, c: 3 });
  assert.deepEqual(unreached, []);
});

test('a module nothing links to is reported unreached', () => {
  assert.deepEqual(compute(tree('x')).unreached, ['x']);
});
