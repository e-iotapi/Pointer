// Tests for tools/flows/check.mjs. Run: node --test tools/flows/check.test.mjs
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { mkdtempSync, mkdirSync, writeFileSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join, dirname } from 'node:path';
import {
  checkSchema, checkRoutes, checkFolders, checkCoChange, unaffected, lintJourney, lintE2eSpec,
  renderMatrix, checkTree, loadToml, parseRoutes, JOURNEYS,
} from './check.mjs';

// Banned tokens are built by concatenation so the skip ratchet does not count this file.
const SKIP = '.sk' + 'ip(';
const XIT = 'x' + 'it(';
const XTEST = 'x' + 'test(';
const DART_SKIP = 'sk' + 'ip: true';

const J = JOURNEYS[0];
const flow = (o = {}) => ({
  id: 'home', title: 'Home', covers: ['lib/features/semester/**'], routes: ['/home'], journey: J,
  browser: 'auto', replays_writes: true, personas: ['student_full'], ...o,
});
const keys = new Set(['student_full', 'admin', 'owner']);
const REAL_JOURNEY = "testWidgets('x', (t) async {\n  await t.tap(find.text('Add'));\n  expect(find.text('A'), findsOneWidget);\n});\n";

test('schema: a valid registry passes', () => {
  assert.deepEqual(checkSchema({ flows: [flow()], redirects: [{ from: '/', to: '/home', reason: 'r' }] }, { accountKeys: keys }), []);
});

test('schema: bad fields fail', () => {
  const p = checkSchema({ flows: [flow({ title: '', covers: [], routes: [], journey: 'test/x_test.dart', browser: 'chrome', replays_writes: 'yes', personas: ['nobody', 'student_full'], denied_personas: ['student_full'] })] }, { accountKeys: keys });
  for (const s of ['title is empty', 'covers must be', 'routes must be', 'journey', 'browser must be', 'replays_writes', "persona 'nobody'", 'both allowed and denied'])
    assert.ok(p.some((x) => x.includes(s)), `${s} in ${p.join('\n')}`);
  assert.ok(checkSchema({ flows: [flow({ covers: ['test/**'] })] }, {}).some((x) => x.includes('not under lib/')));
  assert.ok(checkSchema({ flows: [] }, {}).some((x) => x.includes('no [[flows]]')));
  assert.ok(checkSchema({ flows: [flow()], redirects: [{ from: '/' }] }, {}).some((x) => x.includes('non-empty to')));
});

test('schema: any test/journeys/<name>_test.dart may be registered', () => {
  assert.deepEqual(checkSchema({ flows: [flow({ journey: 'test/journeys/new_flow_journey_test.dart' })] }, { accountKeys: keys }), []);
  for (const j of ['test/journeys/Bad_test.dart', 'test/journeys/sub/x_test.dart', 'test/journeys/x.dart', 'lib/x_test.dart'])
    assert.ok(checkSchema({ flows: [flow({ journey: j })] }, {}).some((x) => x.includes('must match')), j);
});

test('schema: duplicate id fails', () => {
  assert.ok(checkSchema({ flows: [flow(), flow()] }, {}).some((x) => x.includes('duplicate id')));
});

test('schema: missing journey file fails when a root is given', () => {
  const root = mkdtempSync(join(tmpdir(), 'flows-'));
  try {
    assert.ok(checkSchema({ flows: [flow()] }, { root }).some((x) => x.includes('does not exist')));
    mkdirSync(join(root, 'test/journeys'), { recursive: true });
    writeFileSync(join(root, J), REAL_JOURNEY);
    assert.deepEqual(checkSchema({ flows: [flow()] }, { root }), []);
  } finally { rmSync(root, { recursive: true, force: true }); }
});

test('routes: full coverage passes; missing and stale routes fail', () => {
  const reg = { flows: [flow({ routes: ['/home'] })], redirects: [{ from: '/', to: '/home', reason: 'r' }], redirect_aliases: [{ from: '/reviews', to: '/more/reviews', reason: 'r' }] };
  assert.deepEqual(checkRoutes(reg, ['/', '/home']), []);
  assert.ok(checkRoutes(reg, ['/', '/home', '/calendar']).some((x) => x.includes('route /calendar is not covered')));
  assert.ok(checkRoutes({ flows: [flow({ routes: ['/home', '/gone'] })] }, ['/home']).some((x) => x.includes('stale route /gone')));
  assert.ok(checkRoutes({ flows: [flow()], redirects: [{ from: '/old', to: '/home', reason: 'r' }] }, ['/home']).some((x) => x.includes('/old is not in')));
  assert.ok(checkRoutes({ flows: [flow()], redirect_aliases: [{ from: '/home', to: '/x', reason: 'r' }] }, ['/home']).some((x) => x.includes('is a contract route')));
});

test('folders: covered passes; uncovered feature dir and admin file fail', () => {
  const reg = { flows: [flow({ covers: ['lib/features/semester/**', 'lib/admin/**'] })] };
  assert.deepEqual(checkFolders(reg, ['lib/features/semester/a.dart', 'lib/admin/views/b.dart']), []);
  const p = checkFolders({ flows: [flow()] }, ['lib/features/semester/a.dart', 'lib/features/marks/m.dart', 'lib/admin/x.dart']);
  assert.deepEqual(p, ['contracts/flows.toml: lib/admin/x.dart is not covered by any flow', 'contracts/flows.toml: lib/features/marks/ is not covered by any flow']);
});

test('co-change: covered change without journey, registry or trailer fails', () => {
  const p = checkCoChange({ changedFiles: ['lib/features/semester/a.dart'], flows: [flow()] });
  assert.equal(p.length, 1);
  assert.match(p[0], /flow 'home' covers changed lib\/features\/semester\/a\.dart/);
});

test('co-change: journey, registry, or a trailer passes', () => {
  const changed = ['lib/features/semester/a.dart'];
  assert.deepEqual(checkCoChange({ changedFiles: [...changed, J], flows: [flow()] }), []);
  assert.deepEqual(checkCoChange({ changedFiles: [...changed, 'contracts/flows.toml'], flows: [flow()] }), []);
  assert.deepEqual(checkCoChange({ changedFiles: changed, flows: [flow()], messages: 'fix\n\nFlow-Unaffected: home only a comment typo' }), []);
  assert.deepEqual(checkCoChange({ changedFiles: changed, flows: [flow()], messages: 'Flow-Unaffected: all renamed a private helper' }), []);
  assert.deepEqual(checkCoChange({ changedFiles: ['lib/other.dart'], flows: [flow()] }), []);
});

test('co-change: trailer for another flow or with a short reason does not pass', () => {
  const changed = ['lib/features/semester/a.dart'];
  assert.equal(checkCoChange({ changedFiles: changed, flows: [flow()], messages: 'Flow-Unaffected: marks only a comment typo' }).length, 1);
  assert.equal(checkCoChange({ changedFiles: changed, flows: [flow()], messages: 'Flow-Unaffected: home short' }).length, 1);
  assert.deepEqual([...unaffected('Flow-Unaffected: home a long enough reason')], [['home', 'a long enough reason']]);
});

test('journey lint: real journey passes', () => {
  assert.deepEqual(lintJourney('j_test.dart', REAL_JOURNEY), []);
  assert.deepEqual(lintJourney('j_test.dart', REAL_JOURNEY.replace('{', '{ // sk' + 'ip: false\n') + "test('y', () {}, sk" + 'ip: false);'), []);
});

test('journey lint: no interaction fails', () => {
  const p = lintJourney('j_test.dart', "testWidgets('x', (t) async {\n  // await t.tap(find.text('Add'));\n  expect(1, 1);\n});");
  assert.deepEqual(p, ['j_test.dart: no interaction (tap/tapText/tapKey/enterText/drag/step/go/reload/runFuzz/execute)']);
});

test('journey lint: no assertion fails', () => {
  const p = lintJourney('j_test.dart', "testWidgets('x', (t) async { await t.tap(find.text('Add')); });");
  assert.deepEqual(p, ['j_test.dart: no assertion (expect/expectVisible/expectAbsent/expectRoute)']);
});

test('journey lint: a skip argument fails', () => {
  assert.ok(lintJourney('j_test.dart', REAL_JOURNEY.replace('});', `}, ${DART_SKIP});`)).some((x) => x.includes('is not allowed in a journey')));
});

test('e2e lint: silent isVisible skip and skip calls fail; clean spec passes', () => {
  assert.deepEqual(lintE2eSpec('a.spec.mjs', "test('a', async ({ page }) => { await expect(page.getByText('X')).toBeVisible(); });"), []);
  assert.match(lintE2eSpec('a.spec.mjs', 'if (await dismiss.isVisible({ timeout: 10 }).catch(() => false)) { await dismiss.click(); }')[0], /silent skip/);
  assert.match(lintE2eSpec('a.spec.mjs', `test${SKIP}x == null, 'not built');`)[0], /\.skip\( is not allowed/);
  assert.match(lintE2eSpec('a.spec.mjs', `${XIT}'a', () => {});`)[0], /xit/);
  assert.match(lintE2eSpec('a.spec.mjs', `${XTEST}'a', () => {});`)[0], /xtest/);
});

test('e2e lint: only perf and quota specs are exempt from the skip call check', () => {
  const src = `test${SKIP}x == null, 'not built');`;
  for (const f of ['perf', 'quota']) assert.deepEqual(lintE2eSpec(`tools/e2e/specs/${f}.spec.mjs`, src), []);
  assert.equal(lintE2eSpec('tools/e2e/specs/president.spec.mjs', src).length, 1);
  assert.match(lintE2eSpec('tools/e2e/specs/perf.spec.mjs', 'if (await a.isVisible()) {}')[0], /silent skip/);
});

test('matrix: renders a Markdown table', () => {
  const md = renderMatrix({ flows: [flow({ denied_personas: ['admin'] })] });
  assert.equal(md, '| flow | routes | journey | browser | replays_writes | personas |\n|---|---|---|---|---|---|\n'
    + `| home | 1: /home | ${J} | auto | true | student_full (denied: admin) |\n`);
});

test('checkTree: end to end over a fixture tree', () => {
  const root = mkdtempSync(join(tmpdir(), 'flows-'));
  const put = (f, t) => { mkdirSync(dirname(join(root, f)), { recursive: true }); writeFileSync(join(root, f), t); };
  try {
    put('contracts/flows.toml', `[[redirects]]\nfrom = "/"\nto = "/home"\nreason = "root opens the last tab"\n\n[[flows]]\nid = "home"\ntitle = "Home"\ncovers = ["lib/features/semester/**", "lib/admin/**"]\nroutes = ["/home"]\njourney = "${J}"\nbrowser = "auto"\nreplays_writes = true\npersonas = ["student_full"]\n`);
    put('test/app/route_contract.txt', '/\n/home\n');
    put('test_env/accounts.json', JSON.stringify({ accounts: [{ key: 'student_full', email: 'student@example.test' }] }));
    put('lib/features/semester/a.dart', '');
    put('lib/admin/x.dart', '');
    put(J, REAL_JOURNEY);
    put('tools/e2e/specs/a.spec.mjs', "test('a', async () => {});");
    put('tools/e2e/specs/live/b.spec.mjs', `test${SKIP}true);`); // live/ is not linted
    assert.deepEqual(checkTree(root), []);
    assert.equal(loadToml(join(root, 'contracts/flows.toml')).flows[0].id, 'home');
    put('lib/features/marks/m.dart', '');
    put('test/app/route_contract.txt', '/\n/home\n/calendar\n');
    put('tools/e2e/specs/c.spec.mjs', `${XIT}'a', () => {});`);
    put('test/journeys/fake_test.dart', "test('x', () {});");
    const p = checkTree(root);
    for (const s of ['route /calendar', 'lib/features/marks/', 'c.spec.mjs: xit', 'fake_test.dart: no interaction', 'fake_test.dart: no assertion'])
      assert.ok(p.some((x) => x.includes(s)), `${s} in ${p.join('\n')}`);
  } finally { rmSync(root, { recursive: true, force: true }); }
});

test('parseRoutes: ignores blanks and comments', () => {
  assert.deepEqual(parseRoutes('/\n\n# note\n/home\n'), ['/', '/home']);
});
