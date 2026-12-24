import test from 'node:test';
import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { makeFigma } from './build/fake_figma.mjs';
import { generateScreen } from './codegen.mjs';
import { buildPullScript, lintScreenDesign, validateScreenDesign } from './pull.mjs';

const ROOT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '../..');
const json = (f) => JSON.parse(fs.readFileSync(path.join(ROOT, f), 'utf8'));
const ctx = { tokens: json('tools/figma/design/tokens.json'), components: json('tools/figma/design/components.json') };
const fixture = () => json('tools/figma/fixtures/screens/s_demo_stats.json');
const AsyncFunction = Object.getPrototypeOf(async () => {}).constructor;

const SOURCE = '03b - Screen Sources (Generated)';
const DRAFTS = '05 - Feature Development';

/** Page 03b with `Screen / Stats` (Phone and Desktop, data and empty), page 05 with a draft of another screen. */
function fakeFile() {
  const figma = makeFigma({ variables: ['Colour/text', 'Colour/surface', 'Space/md', 'Radii/card'], styles: [{ id: 'S:1', name: 'Type/section' }] });
  const [text, surface, md, card] = ['V:Colour/text', 'V:Colour/surface', 'V:Space/md', 'V:Radii/card'].map((id) => ({ id }));
  const page = (name) => Object.assign(figma.createPage(), { name });
  const source = page(SOURCE);
  const drafts = page(DRAFTS);
  const paint = (v) => figma.variables.setBoundVariableForPaint({ type: 'SOLID', color: { r: 0, g: 0, b: 0 } }, 'color', v);

  const stat = figma.createComponent();
  stat.name = 'StatCard';
  stat.addComponentProperty('label', 'TEXT', 'CGPA');
  stat.addComponentProperty('value', 'TEXT', '{cgpa}');

  const variant = async (device, state) => {
    const root = figma.createComponent();
    root.name = `Device=${device}, State=${state}`;
    root.layoutMode = 'VERTICAL';
    root.itemSpacing = 12;
    root.setBoundVariable('itemSpacing', md);
    root.fills = [paint(surface)];
    root.topLeftRadius = 26;
    root.setBoundVariable('topLeftRadius', card);
    const t = figma.createText();
    root.appendChild(t);
    t.characters = 'Your stats';
    t.name = 'Your stats';
    t.fills = [paint(text)];
    await t.setTextStyleIdAsync('S:1');
    t.x = 40;
    if (state === 'Data') root.appendChild(stat.createInstance());
    return root;
  };
  return { figma, source, drafts, variant };
}

async function pull(figma, screens) {
  return new AsyncFunction('figma', buildPullScript({ screens, fileKey: 'KEY' }))(figma);
}

test('the pull script reads the variants of a Screen set by Device and State, without x or y', async () => {
  const { figma, source, variant } = fakeFile();
  const comps = [];
  for (const d of ['Phone', 'Desktop']) for (const s of ['Data', 'Empty']) comps.push(await variant(d, s));
  const set = figma.combineAsVariants(comps, source);
  set.name = 'Screen / Stats';
  const { screens: [d] } = await pull(figma, [{ title: 'Stats', screen: 's_stats', feature: 'stats' }]);
  assert.deepEqual(validateScreenDesign(d), []);
  assert.equal(d.nodeId, set.id);
  assert.equal(d.owner, 'code');
  assert.deepEqual(d.devices, ['Phone', 'Desktop']);
  assert.deepEqual(Object.keys(d.states), ['data', 'empty']);
  assert.deepEqual(d.states.data.fields, { cgpa: 'String' });
  const root = d.layouts.data;
  assert.equal(root.t, 'frame', 'identical device trees are one layout');
  assert.equal(root.gap, 'md');
  assert.equal(root.fill, 'surface');
  assert.equal(root.radius, 'card');
  assert.deepEqual([root.c[0].style, root.c[0].color, root.c[0].lit], ['section', 'text', true]);
  assert.deepEqual([root.c[1].comp, root.c[1].props], ['StatCard', { label: 'CGPA', value: '{cgpa}' }]);
  assert.doesNotMatch(JSON.stringify(d), /"[xy]":/);
  const { errors, warnings } = lintScreenDesign(d, ctx);
  assert.deepEqual(errors, []);
  assert.equal(warnings.length, 1);
  const out = generateScreen(d, { ...ctx, format: false });
  assert.match(out.files['lib/features/stats/views/stats_view.g.dart'], /StatCard\(label: 'CGPA', value: v\.cgpa\)/);
});

test('a screen only on page 05 is read from there', async () => {
  const { figma, drafts, variant } = fakeFile();
  const set = figma.combineAsVariants([await variant('Phone', 'Data'), await variant('Phone', 'Empty')], drafts);
  set.name = 'Screen / Draft';
  const { screens: [d] } = await pull(figma, [{ title: 'Draft', screen: 's_draft', feature: 'demo', owner: 'figma' }]);
  assert.equal(d.nodeId, set.id);
  assert.equal(d.owner, 'figma');
  await assert.rejects(pull(figma, [{ title: 'Nothing', screen: 's_x', feature: 'demo' }]), /no Screen \/ Nothing/);
});

test('lint passes the fixture', () => {
  assert.deepEqual(lintScreenDesign(fixture(), ctx), { errors: [], warnings: [] });
});

test('lint catches raw values, default names, unnamed data text and missing coverage', () => {
  const d = fixture();
  d.layouts.data.Phone.c.push({ t: 'frame', name: 'Frame 12', dir: 'col', fill: '#FF0000', radius: 7, gap: 13, c: [
    { t: 'text', name: 'Rectangle', text: '8.5', style: 'huge', color: 'text', fontSize: 40 },
  ] });
  delete d.layouts.data.Desktop;
  delete d.layouts.empty;
  const errors = lintScreenDesign(d, ctx).errors.join('\n');
  for (const want of [/fill "#FF0000" is a raw value/, /radius 7 is a raw value/, /gap 13 is a raw value/, /text style "huge"/, /raw "fontSize"/,
    /default Figma layer name "Frame 12"/, /default Figma layer name "Rectangle"/, /unnamed data text "8\.5"/, /device "Desktop" has no layout/, /state "empty" has no layout/]) {
    assert.match(errors, want);
  }
});

test('lint warns on a code-owned screen', () => {
  const d = { ...fixture(), owner: 'code' };
  assert.match(lintScreenDesign(d, ctx).warnings.join(), /code-owned/);
});

test('names that would reach Dart source are checked', () => {
  const d = fixture();
  d.states.data.fields['x; evil()'] = 'String';
  d.actions.push({ name: 'switch' });
  const errors = validateScreenDesign(d).join('\n');
  assert.match(errors, /not a Dart identifier/);
  assert.match(errors, /"switch"/);
});

test('the CLI writes a clean design and refuses one with lint errors under --check-lint', () => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'pull-'));
  try {
    const run = (design) => {
      fs.writeFileSync(path.join(dir, 'raw.json'), JSON.stringify({ screens: [design] }));
      return spawnSync(process.execPath, [path.join(ROOT, 'tools/figma/pull.mjs'), '--from', path.join(dir, 'raw.json'), '--out', path.join(dir, 'out.json'), '--check-lint'], { encoding: 'utf8' });
    };
    const bad = fixture();
    bad.layouts.empty.c[1].name = 'Vector 7';
    assert.equal(run(bad).status, 1);
    assert.ok(!fs.existsSync(path.join(dir, 'out.json')));
    assert.equal(run(fixture()).status, 0);
    assert.deepEqual(JSON.parse(fs.readFileSync(path.join(dir, 'out.json'), 'utf8')), fixture());
  } finally { fs.rmSync(dir, { recursive: true }); }
});
