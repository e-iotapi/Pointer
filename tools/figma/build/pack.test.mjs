import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { pack, packBatches, loader } from './pack.mjs';
import { makeFigma } from './fake_figma.mjs';

const lib = readFileSync(new URL('./lib.js', import.meta.url), 'utf8');
const load = (figma, data) => new Function('figma', 'data', lib)(figma, data);
const AsyncFn = Object.getPrototypeOf(async function () {}).constructor;
const txt = (s) => ({ t: 'text', w: 'Text', w_: 0, h: 0, text: { s, size: 14, weight: 400, color: { v: 'Colour/text' } }, src: 'a.dart:1' });
const VARS = ['Colour/text', 'Colour/surface', 'Space/md', 'Radii/card'];
const setup = () => { const f = makeFigma({ variables: VARS }); return { f, PB: load(f) }; };

function node300() {
  return Array.from({ length: 300 }, (_, i) => ({ t: 'frame', w: 'Box' + i, x: i, y: i, w_: 10, h: 10, fill: { hex: '#112233FF' }, c: [txt('é→✓ ' + i)] }));
}

test('code_under_limit', () => {
  const batches = packBatches('screens', 'screens', node300());
  for (const b of batches) assert.ok(b.loader(b.hash).length < 50000);
  assert.ok(batches.length > 1, 'a 300-node payload is split');
});

test('png_round_trip', async () => {
  const data = { rows: node300(), s: 'é→✓' };
  const { pngPath, hash } = pack('screens', data, 'return data');
  const bytes = new Uint8Array(readFileSync(pngPath));
  const figma = { getImageByHash: () => ({ getBytesAsync: async () => bytes }), currentPage: { findAll: () => [] } };
  const got = await new AsyncFn('figma', loader(hash))(figma);
  assert.deepEqual(got, { kind: 'screens', data });
});

test('loader_under_limit', () => assert.ok(loader('a'.repeat(40)).length < 2000));

test('isDefaultName', () => {
  const { isDefaultName } = load(makeFigma()).pure;
  for (const n of ['Frame 12', 'Rectangle', 'Group 3', 'Vector 7']) assert.equal(isDefaultName(n), true, n);
  for (const n of ['AppCard', 'Stats / Empty / Phone']) assert.equal(isDefaultName(n), false, n);
});

test('layoutProps_maps_flutter_flex', () => {
  const { layoutProps } = load(makeFigma()).pure;
  assert.deepEqual(layoutProps({ dir: 'row', main: 'between', cross: 'center', gap: 8, pad: [4, 16, 4, 16] }), {
    layoutMode: 'HORIZONTAL', primaryAxisAlignItems: 'SPACE_BETWEEN', counterAxisAlignItems: 'CENTER', itemSpacing: 8,
    paddingTop: 4, paddingRight: 16, paddingBottom: 4, paddingLeft: 16,
  });
});

const card = (title) => ({
  cls: 'AppCard', section: 'Cards', slots: ['child'], doc: 'A card',
  variants: [{ name: 'default', sig: 'sig-card', tree: { t: 'frame', w: 'AppCard', comp: 'AppCard', sig: 'sig-card', w_: 200, h: 100, fill: { v: 'Colour/surface' }, layout: { dir: 'col', gap: { v: 'Space/md' }, pad: [8, 8, 8, 8] }, radius: [{ v: 'Radii/card' }, 4, 4, 4],
    c: [txt(title), { t: 'frame', w: 'Slot', slot: [{ of: 'AppCard', f: 'child' }], x: 0, y: 0, w_: 10, h: 10 }] } }],
});
const screen = (extra = []) => ({
  screen: 'home', state: 'full', device: 'Phone', title: 'Home / full / Phone', src: 'home.dart:1',
  tree: { t: 'frame', w: 'Scaffold', w_: 390, h: 800, fill: { v: 'Colour/surface' }, c: [
    { t: 'frame', w: 'AppCard', comp: 'AppCard', sig: 'sig-card', w_: 200, h: 100, c: [txt('Hello'), { t: 'text', slot: [{ of: 'AppCard', f: 'child' }], w_: 0, h: 0, text: { s: 'inside', size: 12, weight: 400, color: { hex: '#000000FF' } } }] },
    ...extra] },
});

test('update_keeps_component_id', async () => {
  const { f, PB } = setup();
  const a = await PB.upsertComponent(card('One'));
  const b = await PB.upsertComponent(card('Two'));
  assert.equal(b.id, a.id);
  const comps = f.page('02').findAll((n) => n.type === 'COMPONENT');
  assert.equal(comps.length, 1);
  assert.equal(comps[0].id, a.variantIds[0]);
  assert.equal(comps[0].findOne((n) => n.type === 'TEXT').characters, 'Two');
  assert.equal(Object.keys(comps[0].componentPropertyDefinitions).length, 1);
  assert.equal(comps[0].boundVariables.itemSpacing.id, 'V:Space/md');
  assert.equal(comps[0].fills[0].boundVariables.color.id, 'V:Colour/surface');
});

test('screen_is_not_duplicated', async () => {
  const { f, PB } = setup();
  await PB.upsertComponent(card('One'));
  const s1 = await PB.placeScreen(screen(), 'Home');
  const s2 = await PB.placeScreen(screen(), 'Home');
  assert.equal(s2.frameId, s1.frameId);
  const frames = f.page('03').findAll((n) => n.type === 'FRAME' && n.annotations.some((a) => a.label === 'id: home · state: full · device: Phone'));
  assert.equal(frames.length, 1);
  assert.equal(f.page('03').findAll((n) => n.type === 'INSTANCE').length, 1);
});

test('slot_content_goes_in_slot', async () => {
  const { f, PB } = setup();
  await PB.upsertComponent(card('One'));
  const st = await PB.placeScreen(screen(), 'Home');
  const inst = f.page('03').findOne((n) => n.type === 'INSTANCE');
  const slot = inst.findOne((n) => n.type === 'SLOT' && n.name === 'child');
  assert.equal(slot.children.length, 1);
  assert.equal(slot.children[0].characters, 'inside');
  assert.equal(inst.componentProperties[Object.keys(inst.componentProperties)[0]].value, 'Hello');
  assert.equal(st.instances, 1);
  assert.equal(st.unlinked, 0);
  assert.deepEqual(st.missingSlots, []);
});

test('missing_sig_is_drawn_raw_and_counted', async () => {
  const { f, PB } = setup();
  await PB.upsertComponent(card('One'));
  const st = await PB.placeScreen(screen([{ t: 'frame', w: 'Ghost', comp: 'Ghost', sig: 'nope', w_: 5, h: 5 }]), 'Home');
  assert.equal(st.unlinked, 1);
  assert.ok(f.page('03').findOne((n) => n.name === 'Ghost (unlinked)'));
  const l = await PB.lint('Home');
  assert.equal(l.missingIds + l.duplicateIds + l.detached, 0);
});

const row = { cls: 'Row', section: 'Cards', slots: [], variants: [{ name: 'default', sig: 'sig-row', tree: { t: 'frame', w: 'Row', comp: 'Row', sig: 'sig-row', w_: 100, h: 20, layout: { dir: 'row' }, c: [txt('row default')] } }] };
const nav = { cls: 'Nav', section: 'Cards', slots: [], variants: [{ name: 'default', sig: 'sig-nav', tree: { t: 'frame', w: 'Nav', comp: 'Nav', sig: 'sig-nav', w_: 200, h: 60, layout: { dir: 'col' }, c: [txt('title default'),
  { t: 'frame', w: 'Row', comp: 'Row', sig: 'sig-row', w_: 100, h: 20, c: [txt('row default')] }] } }] };
const navScreen = (rowChildren) => ({ screen: 'nav', state: 'full', device: 'Phone', title: 'Nav', tree: { t: 'frame', w: 'Scaffold', w_: 390, h: 800, c: [
  { t: 'frame', w: 'Nav', comp: 'Nav', sig: 'sig-nav', w_: 200, h: 60, c: [txt('Real title'), { t: 'frame', w: 'Row', comp: 'Row', sig: 'sig-row', w_: 100, h: 20, c: rowChildren }] }] } });

test('nested_instance_gets_its_text', async () => {
  const { f, PB } = setup();
  await PB.upsertComponent(row); await PB.upsertComponent(nav);
  const st = await PB.placeScreen(navScreen([txt('Real row')]), 'Nav');
  assert.deepEqual(st.nestedMismatch, []);
  const inst = f.page('03').findOne((n) => n.type === 'INSTANCE' && n.name === 'Nav');
  const inner = inst.findOne((n) => n.type === 'INSTANCE');
  assert.equal(inner.findOne((n) => n.type === 'TEXT').characters, 'Real row');
  assert.equal(inst.children[0].characters, 'Real title');
});

test('nested_mismatch_is_reported', async () => {
  const { PB } = setup();
  await PB.upsertComponent(row); await PB.upsertComponent(nav);
  const st = await PB.placeScreen(navScreen([txt('a'), txt('b')]), 'Nav');
  assert.ok(st.nestedMismatch.length >= 1);
  assert.match(st.nestedMismatch[0], /Row/);
});
