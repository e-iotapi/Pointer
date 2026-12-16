import test from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync, existsSync, mkdtempSync, cpSync, readdirSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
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
  assert.equal(baseNames(comps[0].componentPropertyDefinitions).length, 1);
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
  const slot = inst.findOne((n) => n.type === 'SLOT' && n.name === 'Content');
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

// ---- audit items (2026-12-16)
const sbRow = (main) => ({ t: 'frame', w: 'Row', w_: 200, h: 40, layout: { dir: 'row', main, cross: 'center', gap: 0, pad: [0, 0, 0, 0] }, c: [] });
const scr = (c, extra = {}) => ({ screen: 'a', state: 's', device: 'Phone', title: 'A', tree: { t: 'frame', w: 'Root', w_: 300, h: 300, c }, ...extra });

test('flutter_main_axis_names', async () => {
  const { layoutProps } = load(makeFigma()).pure;
  assert.equal(layoutProps({ dir: 'row', main: 'spaceBetween' }).primaryAxisAlignItems, 'SPACE_BETWEEN');
  assert.equal(layoutProps({ dir: 'row', main: 'between' }).primaryAxisAlignItems, 'SPACE_BETWEEN');
  assert.equal(layoutProps({ dir: 'row', main: 'spaceEvenly' }).primaryAxisAlignItems, 'SPACE_BETWEEN');
  const { f, PB } = setup();
  const st = await PB.placeScreen(scr([sbRow('spaceBetween'), sbRow('spaceAround'), sbRow('spaceEvenly')]), 'S');
  assert.equal(st.approxJustify, 2);
  assert.equal(f.page('03').findAll((n) => n.name === 'Row')[0].primaryAxisAlignItems, 'SPACE_BETWEEN');
});

test('raw_text_font_mapping', async () => {
  const { f, PB } = setup();
  const t = (family, weight) => ({ t: 'text', w: 'Text', w_: 0, h: 0, text: { s: family + weight, family, size: 12, weight, color: { hex: '#000000FF' } } });
  const st = await PB.placeScreen(scr([t('MontserratFull', 800), t('Nope', 400)]), 'S');
  const [a, b] = f.page('03').findAll((n) => n.type === 'TEXT');
  assert.deepEqual(a.fontName, { family: 'Montserrat', style: 'ExtraBold' });
  assert.deepEqual(st.fontFailed, ['Nope Regular']);
  assert.notEqual(b.fontName && b.fontName.family, 'Montserrat');
});

test('single_component_gains_variants', async () => {
  const { f, PB } = setup();
  const def = (variants) => ({ cls: 'Chip', section: 'S', slots: [], variants: variants.map(([name, sig]) => ({ name, sig, tree: { t: 'frame', w: 'Chip', comp: 'Chip', sig, w_: 50, h: 20, c: [txt(name)] } })) });
  const a = await PB.upsertComponent(def([['k=a', 'sa']]));
  const b = await PB.upsertComponent(def([['k=a', 'sa'], ['k=b', 'sb']]));
  assert.equal(b.variantIds.length, 2);
  assert.equal(new Set(b.variantIds).size, 2);
  assert.equal(b.variantIds[0], a.variantIds[0]);
  // a later run: sb moves to the front and is renamed; matched by sig, so ids hold
  const c = await PB.upsertComponent(def([['k=b2', 'sb'], ['k=a', 'sa'], ['k=c', 'sc']]));
  assert.equal(c.variantIds[0], b.variantIds[1]);
  assert.equal(c.variantIds[1], b.variantIds[0]);
  assert.equal(f.page('02').findAll((n) => n.type === 'COMPONENT_SET').length, 1);
});

test('lint_loads_pages_and_checks_strokes', async () => {
  const { f, PB } = setup();
  await PB.placeScreen(scr([{ t: 'frame', w: 'Boxy', w_: 10, h: 10, stroke: { c: { hex: '#FF0000FF' }, w: 1 } }]), 'S');
  f.loaded.clear(); f.loaded.add(f.page('00')); await f.setCurrentPageAsync(f.page('00')); // a new call: pages not loaded yet
  const l = await PB.lint('S');
  assert.ok(l.unboundPaints >= 1, 'a raw stroke counts');
  assert.ok((await PB.lint()).unboundPaints >= 1, 'no name: every section is checked');
});

test('loader_cleans_the_start_page', async () => {
  const { pngPath, hash } = pack('screens', {}, 'return figma.setCurrentPageAsync(figma.other)');
  const bytes = new Uint8Array(readFileSync(pngPath));
  const log = [];
  const start = { findAll: () => { log.push('start'); return []; } }, other = { findAll: () => { log.push('other'); return []; } };
  const figma = { currentPage: start, getImageByHash: () => ({ getBytesAsync: async () => bytes }), async setCurrentPageAsync(p) { figma.currentPage = p; } };
  figma.other = other;
  await new AsyncFn('figma', loader(hash))(figma);
  assert.deepEqual(log, ['start']);
});

test('single_line_text_hugs_its_content', async () => {
  const { f, PB } = setup();
  const t = (h) => ({ t: 'text', w: 'Text', w_: 40, h, x: 0, y: 0, text: { s: 'Label', family: 'Montserrat', size: 14, weight: 400, color: { hex: '#000000FF' } } });
  await PB.placeScreen(scr([t(18), t(60)]), 'S');
  const [one, many] = f.page('03').findAll((n) => n.type === 'TEXT');
  assert.equal(one.textAutoResize, 'WIDTH_AND_HEIGHT');
  assert.equal(many.textAutoResize, 'HEIGHT');
});

// ---- design review additions
const ptxt = (s, prop) => ({ ...txt(s), prop });
const rowDef = (variants) => ({ cls: 'CardRow', section: 'S', slots: [], variants: variants.map(([name, sig, texts]) => ({ name, sig, tree: { t: 'frame', w: 'CardRow', comp: 'CardRow', sig, w_: 100, h: 40, layout: { dir: 'col' }, c: texts } })) });
const rowInst = (sig, texts) => ({ t: 'frame', w: 'CardRow', comp: 'CardRow', sig, w_: 100, h: 40, c: texts });
const baseNames = (o) => Object.keys(o).filter((k) => o[k].type === 'TEXT').map((k) => k.split('#')[0]).sort();

test('text_properties_use_prop_names', async () => {
  const { f, PB } = setup();
  const def = rowDef([['a', 'sa', [ptxt('Title', 'title'), txt('free one'), txt('free two')]]]);
  const r = await PB.upsertComponent(def);
  const comp = await f.getNodeByIdAsync(r.id);
  assert.deepEqual(baseNames(comp.componentPropertyDefinitions), ['text', 'text 2', 'title']);
  const keys = Object.keys(comp.componentPropertyDefinitions).sort();
  await PB.upsertComponent(def); // second run keeps the properties and their ids
  assert.deepEqual(Object.keys(comp.componentPropertyDefinitions).sort(), keys);
  const st = await PB.placeScreen(scr([rowInst('sa', [ptxt('Real title', 'title'), txt('one'), txt('two')])]), 'S');
  const inst = f.page('03').findOne((n) => n.type === 'INSTANCE');
  const val = (b) => inst.componentProperties[Object.keys(inst.componentProperties).find((k) => k.split('#')[0] === b)].value;
  assert.deepEqual([val('title'), val('text'), val('text 2')], ['Real title', 'one', 'two']);
  assert.deepEqual(st.nestedMismatch, []);
});

test('optional_text_keeps_its_own_property', async () => {
  const { f, PB } = setup();
  const r = await PB.upsertComponent(rowDef([
    ['two', 's2', [ptxt('T', 'title'), ptxt('V', 'value')]],
    ['three', 's3', [ptxt('T', 'title'), ptxt('S', 'subtitle'), ptxt('V', 'value')]]]));
  const set = await f.getNodeByIdAsync(r.id);
  assert.deepEqual(baseNames(set.componentPropertyDefinitions), ['subtitle', 'title', 'value']);
  await PB.placeScreen(scr([rowInst('s2', [ptxt('Hello', 'title'), ptxt('42', 'value')])]), 'S');
  const inst = f.page('03').findOne((n) => n.type === 'INSTANCE');
  const val = (b) => inst.componentProperties[Object.keys(inst.componentProperties).find((k) => k.split('#')[0] === b)].value;
  assert.equal(val('value'), '42');
  assert.notEqual(val('subtitle'), '42');
});

test('nested_instances_are_exposed', async () => {
  const { f, PB } = setup();
  await PB.upsertComponent(row); const r = await PB.upsertComponent(nav);
  const main = await f.getNodeByIdAsync(r.id);
  assert.equal(main.findOne((n) => n.type === 'INSTANCE').isExposedInstance, true);
});

test('raw_fill_and_radius_become_overrides', async () => {
  const { f, PB } = setup();
  const chip = (fill) => ({ cls: 'Chip', section: 'S', slots: [], variants: [{ name: 'a', sig: 'sc', tree: { t: 'frame', w: 'Chip', comp: 'Chip', sig: 'sc', w_: 50, h: 20, fill, radius: [4, 4, 4, 4], c: [] } }] });
  await PB.upsertComponent(chip({ hex: '#FF0000FF' }));
  const inst = (fill) => ({ t: 'frame', w: 'Chip', comp: 'Chip', sig: 'sc', w_: 50, h: 20, fill, radius: [12, 12, 12, 12], c: [] });
  const st = await PB.placeScreen(scr([inst({ hex: '#0000FFFF' })]), 'S');
  const i = f.page('03').findOne((n) => n.type === 'INSTANCE');
  assert.deepEqual(i.fills[0].color, { r: 0, g: 0, b: 1 });
  assert.equal(i.topLeftRadius, 12);
  assert.equal(st.overrides, 5);
  // a bound fill on the main is never replaced by a raw one
  const { f: f2, PB: PB2 } = setup();
  await PB2.upsertComponent(chip({ v: 'Colour/surface' }));
  const st2 = await PB2.placeScreen(scr([inst({ hex: '#0000FFFF' })]), 'S');
  assert.equal(f2.page('03').findOne((n) => n.type === 'INSTANCE').fills[0].boundVariables.color.id, 'V:Colour/surface');
  assert.equal(st2.overrides, 4);
});

test('rerun_does_not_pile_up_slot_properties', async () => {
  const { f, PB } = setup();
  const r = await PB.upsertComponent(card('One'));
  await PB.upsertComponent(card('Two'));
  const comp = await f.getNodeByIdAsync(r.id);
  assert.equal(Object.values(comp.componentPropertyDefinitions).filter((d) => d.type === 'SLOT').length, 1);
  assert.equal(comp.findAll((n) => n.type === 'SLOT').length, 1);
});

test('bound_colour_override_stays_bound', async () => {
  const { f, PB } = setup();
  const card = { cls: 'AppCard', section: 'S', slots: [], variants: [{ name: 'a', sig: 'sk', tree: { t: 'frame', w: 'AppCard', comp: 'AppCard', sig: 'sk', w_: 50, h: 20, fill: { v: 'Colour/surface' }, c: [] } }] };
  await PB.upsertComponent(card);
  const inst = (fill) => ({ t: 'frame', w: 'AppCard', comp: 'AppCard', sig: 'sk', w_: 50, h: 20, fill, c: [] });
  const st = await PB.placeScreen(scr([inst({ v: 'Colour/text' })]), 'S');
  const i = f.page('03').findOne((n) => n.type === 'INSTANCE');
  assert.equal(i.fills[0].boundVariables.color.id, 'V:Colour/text');
  assert.equal(st.overrides, 1);
});

test('wrapper_child_fills_its_parent', async () => {
  const { f, PB } = setup();
  await PB.upsertComponent(row);
  const wrapper = (layout, hug) => ({ cls: 'Ink', section: 'S', slots: [], variants: [{ name: 'a', sig: 'si', tree: { t: 'frame', w: 'Ink', comp: 'Ink', sig: 'si', w_: 100, h: 20, layout, hug, c: [{ t: 'frame', w: 'Row', comp: 'Row', sig: 'sig-row', w_: 100, h: 20, x: 5, y: 5, c: [txt('x')] }] } }] });
  const r = await PB.upsertComponent(wrapper(undefined, 'h'));
  const kid = (await f.getNodeByIdAsync(r.id)).findOne((n) => n.type === 'INSTANCE');
  const main = await f.getNodeByIdAsync(r.id);
  assert.notEqual(main.layoutMode, 'NONE', 'a wrapper without layout gets one round its one child');
  assert.equal(kid.layoutSizingHorizontal, 'FILL');
  assert.equal(main.layoutSizingVertical, 'HUG', 'a wrapper that hugs grows with it');
  const { f: f3, PB: PB3 } = setup();
  await PB3.upsertComponent(row);
  const kid3 = (await f3.getNodeByIdAsync((await PB3.upsertComponent(wrapper(undefined))).id)).findOne((n) => n.type === 'INSTANCE');
  assert.equal(kid3.layoutSizingVertical, 'FILL', 'a wrapper that does not hug keeps the app height');
  const { f: f2, PB: PB2 } = setup();
  await PB2.upsertComponent(row);
  const r2 = await PB2.upsertComponent(wrapper({ dir: 'col' }));
  const kid2 = (await f2.getNodeByIdAsync(r2.id)).findOne((n) => n.type === 'INSTANCE');
  assert.equal(kid2.layoutSizingHorizontal, 'FILL');
  assert.equal(kid2.layoutSizingVertical, 'FILL');
});

test('padding_and_gap_override_on_instance', async () => {
  const { f, PB } = setup();
  const box = (gap, pad, innerGap) => ({ t: 'frame', w: 'Box', comp: 'Box', sig: 'sb', w_: 100, h: 60, layout: { dir: 'col', gap, pad }, c: [{ t: 'frame', w: 'Inner', w_: 50, h: 20, layout: { dir: 'row', gap: innerGap, pad: [0, 0, 0, 0] }, c: [] }] });
  await PB.upsertComponent({ cls: 'Box', section: 'S', slots: [], variants: [{ name: 'a', sig: 'sb', tree: box(4, [8, 8, 8, 8], 2) }] });
  const st = await PB.placeScreen(scr([box({ v: 'Space/md' }, [16, 8, 8, 8], 10)]), 'S');
  const i = f.page('03').findOne((n) => n.type === 'INSTANCE');
  assert.equal(i.boundVariables.itemSpacing.id, 'V:Space/md');
  assert.equal(i.paddingTop, 16);
  assert.equal(i.paddingLeft, 8);
  assert.equal(i.children[0].itemSpacing, 10, 'the nested layer too');
  assert.equal(st.overrides, 3);
});

// ---- round 3
const slotMark = (...chain) => ({ slot: chain.map(([of, f]) => ({ of, f })) });
const acDef = { cls: 'AC', section: 'S', slots: ['child'], variants: [{ name: 'a', sig: 'sA', tree: { t: 'frame', w: 'AC', comp: 'AC', sig: 'sA', w_: 100, h: 80, layout: { dir: 'col' }, c: [txt('hdr'), { t: 'frame', w: 'Slot', ...slotMark(['AC', 'child']), w_: 10, h: 10 }] } }] };
const rowN = (s, ...chain) => ({ ...txt(s), ...slotMark(...chain) });
const rgTree = (rows) => ({ t: 'frame', w: 'RG', comp: 'RG', sig: 'sR', w_: 100, h: 80, c: [{ t: 'frame', w: 'AC', comp: 'AC', sig: 'sA', w_: 100, h: 80, c: [txt('hdr'), ...rows] }] });
const rgDef = { cls: 'RG', section: 'S', slots: ['children'], variants: [{ name: 'a', sig: 'sR', tree: rgTree([rowN('sample', ['RG', 'children'], ['AC', 'child'])]) }] };

test('wrapper_slot_is_filled_on_the_placed_instance', async () => {
  const { f, PB } = setup();
  await PB.upsertComponent(acDef);
  const r = await PB.upsertComponent(rgDef);
  const main = await f.getNodeByIdAsync(r.id);
  assert.equal(main.children.filter((n) => n.type === 'SLOT').length, 0, 'the wrapper has no slot of its own');
  assert.equal(Object.values(main.componentPropertyDefinitions).filter((d) => d.type === 'SLOT').length, 0);
  assert.equal(main.findAll((n) => n.type === 'TEXT' && n.characters === 'sample').length, 0, 'sample rows are not baked in');
  const mk = (...rows) => rgTree(rows.map((s) => rowN(s, ['RG', 'children'], ['AC', 'child'])));
  const st = await PB.placeScreen(scr([mk('row 1', 'row 2')]), 'S');
  const inst = f.page('03').findOne((n) => n.type === 'INSTANCE' && n.name === 'RG');
  const slot = inst.findOne((n) => n.type === 'SLOT');
  assert.deepEqual(slot.children.map((c) => c.characters), ['row 1', 'row 2']);
  assert.deepEqual(st.missingSlots, []);
  assert.deepEqual(st.nestedMismatch, []);
});

test('nested_instance_in_a_main_gets_overrides', async () => {
  const { f, PB } = setup();
  const inner = { cls: 'In', section: 'S', slots: [], variants: [{ name: 'a', sig: 'sIn', tree: { t: 'frame', w: 'In', comp: 'In', sig: 'sIn', w_: 10, h: 10, fill: { hex: '#FF0000FF' }, c: [] } }] };
  const outer = { cls: 'Out', section: 'S', slots: [], variants: [{ name: 'a', sig: 'sOut', tree: { t: 'frame', w: 'Out', comp: 'Out', sig: 'sOut', w_: 10, h: 10, c: [{ t: 'frame', w: 'In', comp: 'In', sig: 'sIn', w_: 10, h: 10, fill: { hex: '#0000FFFF' }, c: [] }] } }] };
  await PB.upsertComponent(inner);
  const r = await PB.upsertComponent(outer);
  const kid = (await f.getNodeByIdAsync(r.id)).findOne((n) => n.type === 'INSTANCE');
  assert.deepEqual(kid.fills[0].color, { r: 0, g: 0, b: 1 });
  assert.equal(r.stats.overrides, 1);
});

test('icons_are_found_by_sig_on_page_01', async () => {
  const { f, PB } = setup();
  await f.setCurrentPageAsync(f.page('01'));
  const ic = f.createComponent(); ic.name = 'Icon/home'; ic.description = 'Home\nsig:icon-58136';
  const ic2 = f.createComponent(); ic2.name = 'Icon/other'; ic2.description = 'sig:icon-1';
  await f.setCurrentPageAsync(f.page('00'));
  const icon = (cp) => ({ t: 'icon', w: 'Icon', w_: 24, h: 24, icon: { cp, size: 24, color: { v: 'Colour/text' } } });
  const st = await PB.placeScreen(scr([icon(58136), icon(999)]), 'S');
  const insts = f.page('03').findAll((n) => n.type === 'INSTANCE');
  assert.equal(insts.length, 1);
  assert.equal(insts[0].mainComponent, ic);
  assert.deepEqual(st.missingIcons, [999]);
});

test('images_use_the_uploaded_hash', async () => {
  const { f, PB } = setup();
  f.images.add('abc123');
  await PB.setImages({ 'assets/a.png': 'abc123' });
  const img = (p) => ({ t: 'image', w: 'CustomPaint', w_: 30, h: 30, x: 0, y: 0, image: p });
  const st = await PB.placeScreen(scr([img('assets/a.png'), img('assets/b.png')]), 'S');
  const [a, b] = f.page('03').findAll((n) => n.type === 'RECTANGLE');
  assert.deepEqual(a.fills[0], { type: 'IMAGE', imageHash: 'abc123', scaleMode: 'FILL' });
  assert.equal(b.fills[0].type, 'SOLID');
  assert.equal(st.missingImages, 1);
});

test('bound_paint_carries_the_resolved_colour', async () => {
  const { f, PB } = setup();
  await PB.placeScreen(scr([]), 'S');
  await PB.placeScreen({ ...scr([]), tree: { t: 'frame', w: 'Root', w_: 300, h: 300, fill: { v: 'Colour/surface' }, c: [] } }, 'S');
  const fr = f.page('03').findAll((n) => n.type === 'FRAME')[0];
  assert.deepEqual(fr.fills[0].color, { r: 0.5, g: 0.5, b: 0.5 }, 'not the black base, which Figma would keep and render');
  assert.equal(fr.fills[0].boundVariables.color.id, 'V:Colour/surface');
});

test('outer_frame_overrides_add_and_remove', async () => {
  const { f, PB } = setup();
  const fx = (blur) => [{ c: '#00000040', x: 0, y: 2, blur, spread: 0 }];
  const comp = (cls, sig, extra) => ({ cls, section: 'S', slots: [], variants: [{ name: 'a', sig, tree: { t: 'frame', w: cls, comp: cls, sig, w_: 50, h: 20, layout: { dir: 'row', main: 'start', cross: 'center' }, ...extra, c: [] } }] });
  await PB.upsertComponent(comp('Has', 'sh', { stroke: { c: { hex: '#FF0000FF' }, w: 1 }, shadow: fx(4), clip: false }));
  await PB.upsertComponent(comp('Bare', 'sb', {}));
  const node = (cls, sig, extra) => ({ t: 'frame', w: cls, comp: cls, sig, w_: 50, h: 20, layout: { dir: 'row', main: 'center', cross: 'center' }, c: [], ...extra });
  const st = await PB.placeScreen(scr([
    node('Has', 'sh', { clip: true, shadow: fx(8), radius: [{ v: 'Radii/card' }, 0, 0, 0] }),
    node('Bare', 'sb', { stroke: { c: { hex: '#0000FFFF' }, w: 2 }, shadow: fx(4) })]), 'S');
  const [has, bare] = f.page('03').findAll((n) => n.type === 'INSTANCE');
  assert.equal(has.strokes.length, 0, 'stroke removed');
  assert.equal(has.effects[0].radius, 8, 'shadow changed');
  assert.equal(has.clipsContent, true);
  assert.equal(has.primaryAxisAlignItems, 'CENTER');
  assert.equal(has.boundVariables.topLeftRadius.id, 'V:Radii/card');
  assert.deepEqual(bare.strokes[0].color, { r: 0, g: 0, b: 1 }, 'stroke added');
  assert.equal(bare.strokeWeight, 2);
  assert.equal(bare.effects.length, 1, 'shadow added');
  assert.equal(st.overrides, 9, 'has: stroke, shadow, clip, align, radius; bare: stroke colour, weight, shadow, align');
});

test('slot_stacks_its_content', async () => {
  const { f, PB } = setup();
  const r = await PB.upsertComponent(card('One'));
  const slot = (await f.getNodeByIdAsync(r.id)).findOne((n) => n.type === 'SLOT');
  assert.equal(slot.layoutMode, 'VERTICAL');
});

// ---- 7c: script fixes
const cdiv = { t: 'frame', w: 'CardDivider', comp: 'CardDivider', sig: 'sD', w_: 100, h: 1, c: [] };
const colOf = (rows) => ({ t: 'frame', w: 'Column', w_: 100, h: 80, layout: { dir: 'col', gap: 0, pad: [0, 0, 0, 0] }, ...slotMark(['AC', 'child']), c: rows });
const rgTree2 = (rows) => ({ t: 'frame', w: 'RG', comp: 'RG', sig: 'sR', w_: 100, h: 80, c: [{ t: 'frame', w: 'AC', comp: 'AC', sig: 'sA', w_: 100, h: 80, c: [txt('hdr'), colOf(rows.flatMap((s, i) => (i ? [cdiv] : []).concat([rowN(s, ['RG', 'children'])])))] }] });
const rgDef2 = { cls: 'RG', section: 'S', slots: ['children'], variants: [{ name: 'a', sig: 'sR', tree: rgTree2(['sample 1', 'sample 2']) }] };

test('rows_behind_a_column_reach_the_inner_slot', async () => {
  const { f, PB } = setup();
  await PB.upsertComponent(acDef);
  const r = await PB.upsertComponent(rgDef2);
  const main = await f.getNodeByIdAsync(r.id);
  assert.equal(main.findAll((n) => n.type === 'TEXT' && /sample/.test(n.characters)).length, 0, 'no sample rows in the main');
  assert.equal(main.findAll((n) => /^CardDivider/.test(n.name)).length, 0, 'no dividers in the main');
  assert.equal(main.children.filter((n) => n.type === 'SLOT').length, 0, 'no stray slot beside the card');
  assert.ok(main.description.startsWith('Put rows into the card inside it: select the card, then Content.'));
  const st = await PB.placeScreen(scr([rgTree2(['row 1', 'row 2', 'row 3'])]), 'S');
  const slot = f.page('03').findOne((n) => n.type === 'INSTANCE' && n.name === 'RG').findOne((n) => n.type === 'SLOT');
  assert.equal(slot.name, 'Content');
  assert.deepEqual(slot.findAll((n) => n.type === 'TEXT').map((n) => n.characters), ['row 1', 'row 2', 'row 3']);
  assert.equal(slot.findAll((n) => /^CardDivider/.test(n.name)).length, 2, 'dividers travel with the column');
  assert.deepEqual(st.missingSlots, []);
  assert.deepEqual(st.nestedMismatch, []);
});

test('main_keeps_real_fixed_content_behind_the_column', async () => {
  const { f, PB } = setup();
  await PB.upsertComponent(acDef);
  const tree = rgTree2(['s1']);
  tree.c[0].c[1].c.unshift(txt('Fixed title'));
  const r = await PB.upsertComponent({ ...rgDef2, variants: [{ name: 'a', sig: 'sR', tree }] });
  const main = await f.getNodeByIdAsync(r.id);
  assert.equal(main.findAll((n) => n.type === 'TEXT' && n.characters === 'Fixed title').length, 1);
  assert.equal(main.findAll((n) => n.type === 'TEXT' && n.characters === 's1').length, 0);
});

test('rebuilding_a_wrapper_does_not_touch_nested_slots', async () => {
  const { f, PB } = setup();
  await PB.upsertComponent(acDef);
  const r1 = await PB.upsertComponent(rgDef2);
  const r2 = await PB.upsertComponent(rgDef2);
  assert.equal(r1.id, r2.id);
  const main = await f.getNodeByIdAsync(r2.id);
  assert.equal(main.findAll((n) => n.type === 'SLOT').length, 1, 'only the nested instance slot');
  // a component with a slot of its own is rebuilt too
  const a1 = await PB.upsertComponent(acDef), a2 = await PB.upsertComponent(acDef);
  assert.equal(a1.id, a2.id);
});

test('slot_names_are_words', async () => {
  const { f, PB } = setup();
  const two = { cls: 'Two', section: 'S', slots: ['titleBadge', 'child'], variants: [{ name: 'a', sig: 'sT', tree: { t: 'frame', w: 'Two', comp: 'Two', sig: 'sT', w_: 100, h: 80, layout: { dir: 'col' }, c: [{ t: 'frame', w: 'S1', ...slotMark(['Two', 'titleBadge']), w_: 1, h: 1 }, { t: 'frame', w: 'S2', ...slotMark(['Two', 'child']), w_: 1, h: 1 }] } }] };
  const r = await PB.upsertComponent(two);
  const names = (await f.getNodeByIdAsync(r.id)).children.filter((n) => n.type === 'SLOT').map((n) => n.name).sort();
  assert.deepEqual(names, ['Child', 'Title badge']);
  assert.match((await f.getNodeByIdAsync(r.id)).description, /(^|\n)slots:Title badge=titleBadge,Child=child/);
  const one = await PB.upsertComponent(acDef);
  assert.equal((await f.getNodeByIdAsync(one.id)).findOne((n) => n.type === 'SLOT').name, 'Content');
  assert.match((await f.getNodeByIdAsync(one.id)).description, /(^|\n)slots:Content=child/);
});

test('flex_children_and_slot_rows_fill', async () => {
  const { f, PB } = setup();
  const kid = (extra) => ({ t: 'frame', w: 'K', w_: 20, h: 20, c: [], ...extra });
  const tree = { t: 'frame', w: 'Root', w_: 300, h: 300, layout: { dir: 'row', gap: 0, pad: [0, 0, 0, 0] }, c: [kid({ flex: 1 }), kid({ flex: 1, fit: 'loose' }), kid({})] };
  await PB.placeScreen({ screen: 'a', state: 's', device: 'Phone', title: 'A', tree }, 'S');
  const [a, b, c] = f.page('03').findOne((n) => n.name === 'A').children;
  assert.equal(a.layoutSizingHorizontal, 'FILL');
  assert.equal(b.layoutSizingHorizontal, undefined, 'Flexible loose keeps its size');
  assert.equal(c.layoutSizingHorizontal, undefined);
  // rows in a vertical slot fill its width
  await PB.upsertComponent(acDef);
  await PB.upsertComponent(rgDef2);
  const st = await PB.placeScreen(scr([rgTree2(['row 1'])]), 'S');
  assert.deepEqual(st.missingSlots, []);
  const row = f.page('03').findOne((n) => n.type === 'INSTANCE' && n.name === 'RG').findOne((n) => n.type === 'SLOT').findOne((n) => n.type === 'TEXT');
  assert.equal(row.parent.layoutSizingHorizontal, 'FILL');
});

test('raw_radius_overrides_a_bound_one', async () => {
  const { f, PB } = setup();
  await PB.upsertComponent({ cls: 'Chip', section: 'S', slots: [], variants: [{ name: 'a', sig: 'sc', tree: { t: 'frame', w: 'Chip', comp: 'Chip', sig: 'sc', w_: 50, h: 20, radius: [{ v: 'Radii/card' }, { v: 'Radii/card' }, { v: 'Radii/card' }, { v: 'Radii/card' }], c: [] } }] });
  await PB.placeScreen(scr([{ t: 'frame', w: 'Chip', comp: 'Chip', sig: 'sc', w_: 50, h: 20, radius: [12, 12, 12, 12], c: [] }]), 'S');
  const i = f.page('03').findOne((n) => n.type === 'INSTANCE');
  assert.equal(i.topLeftRadius, 12);
  assert.equal(i.boundVariables.topLeftRadius, undefined, 'unbound first');
});

// Real trees: the five screens with the most grouped cards place with no missing slot (skipped when build/figma_final is absent).
const FINAL = new URL('../../../build/figma_final/trees', import.meta.url);
test('five_trial_screens_leave_no_missing_slot', { skip: !existsSync(FINAL), timeout: 300000 }, async () => {
  const { resolveAll } = await import('../resolve.mjs');
  const dir = mkdtempSync(join(tmpdir(), 'figma-final-'));
  cpSync(FINAL, join(dir, 'trees'), { recursive: true });
  const { kit } = resolveAll(dir);
  const files = readdirSync(join(dir, 'resolved')).filter((x) => /\.default\.Phone\.json$/.test(x) && x !== 'kit.json');
  const groups = (t) => { let n = 0; const w = (x) => { if (x.comp === 'RowGroup' || x.comp === 'InkCard' || x.comp === 'SliverRowGroup') n++; (x.c || []).forEach(w); }; w(t); return n; };
  const screens = files.map((x) => JSON.parse(readFileSync(join(dir, 'resolved', x), 'utf8'))).sort((a, b) => groups(b.tree) - groups(a.tree)).slice(0, 5);
  const has = (t, c) => t.comp === c || (t.c || []).some((x) => has(x, c));
  const sliver = files.map((x) => JSON.parse(readFileSync(join(dir, 'resolved', x), 'utf8'))).find((x) => has(x.tree, 'SliverRowGroup'));
  if (sliver && !screens.includes(sliver)) screens.push(sliver);
  assert.ok(groups(screens[0].tree) > 0);
  const names = new Set();
  const walk = (x) => { for (const p of [x.fill, x.stroke && x.stroke.c, x.text && x.text.color, x.icon && x.icon.color]) if (p && p.v) names.add(p.v); for (const r of [...(x.radius || []), x.layout && x.layout.gap, ...((x.layout && x.layout.pad) || [])]) if (r && r.v) names.add(r.v); (x.c || []).forEach(walk); };
  kit.forEach((c) => c.variants.forEach((v) => walk(v.tree))); screens.forEach((s) => walk(s.tree));
  const f = makeFigma({ variables: [...names] }), PB = load(f);
  for (const c of kit) await PB.upsertComponent(c);
  const bad = [];
  for (const s of screens) { const st = await PB.placeScreen({ screen: s.screen, state: s.state, device: s.device, title: s.screen, tree: s.tree }, 'T'); bad.push(...st.missingSlots.map((m) => s.screen + ': ' + m)); }
  assert.deepEqual(bad, []);
});

test('padded container without dir: a row, centred where the child is, at the start where it is not', async () => {
  const { f, PB } = setup();
  const pill = (x, y, cls) => ({ cls, section: 'S', slots: [], variants: [{ name: 'a', sig: 's' + cls, tree: { t: 'frame', w: cls, comp: cls, sig: 's' + cls, w_: 200, h: 40, layout: { pad: [0, 10, 0, 10] }, c: [{ ...txt('hi'), x, y, w_: 20, h: 16 }] } }] });
  const m = await f.getNodeByIdAsync((await PB.upsertComponent(pill(90, 12, 'P'))).id);
  assert.deepEqual([m.layoutMode, m.primaryAxisAlignItems, m.counterAxisAlignItems], ['HORIZONTAL', 'CENTER', 'CENTER']);
  const n = await f.getNodeByIdAsync((await PB.upsertComponent(pill(10, 0, 'Q'))).id);
  assert.deepEqual([n.primaryAxisAlignItems, n.counterAxisAlignItems], ['MIN', 'MIN'], 'not centred: at the start');
});

test('children stacked in one column with no direction become a column with the true gaps', async () => {
  const { f, PB } = setup();
  const kid = (name, y, h) => fr(name, 100, h, { x: 18, y });
  const tree = fr('Page', 200, 300, { c: [kid('A', 16, 40), kid('B', 68, 40), kid('C', 120, 40)] });
  await PB.placeScreen(scr([tree]), 'S');
  const p = col(f.page('03'), 'Page');
  assert.deepEqual([p.layoutMode, p.itemSpacing, p.paddingTop, p.paddingLeft, p.paddingRight, p.paddingBottom], ['VERTICAL', 12, 16, 18, 82, 140]);
  const tree2 = fr('Page2', 200, 300, { c: [kid('A', 16, 40), kid('B', 68, 40), kid('C', 130, 40)] });
  await PB.placeScreen({ ...scr([tree2]), screen: 'b' }, 'S');
  assert.deepEqual(col(f.page('03'), 'Page2').children.map((c) => c.name), ['A', 'Space 12', 'B', 'Space 22', 'C']);
  const free = fr('Free', 300, 200, { c: [fr('A', 100, 100), fr('B', 100, 100, { x: 50, y: 50 })] });
  await PB.placeScreen({ ...scr([free]), screen: 'c' }, 'S');
  assert.equal(col(f.page('03'), 'Free').layoutMode, 'NONE', 'overlapping children stay free');
});

test('lone_icon_is_not_a_wrapper_and_gets_size_and_colour', async () => {
  const { f, PB } = setup();
  await f.setCurrentPageAsync(f.page('01'));
  const ic = f.createComponent(); ic.name = 'Icon/home'; ic.description = 'sig:icon-7'; ic.width = 24;
  const vec = f.createRectangle(); ic.appendChild(vec); vec.type = 'VECTOR';
  await f.setCurrentPageAsync(f.page('00'));
  const r = await PB.upsertComponent({ cls: 'Btn', section: 'S', slots: [], variants: [{ name: 'a', sig: 'sb', tree: { t: 'frame', w: 'Btn', comp: 'Btn', sig: 'sb', w_: 40, h: 40, c: [{ t: 'icon', w: 'Btn', x: 10, y: 10, w_: 20, h: 20, icon: { cp: 7, size: 20, color: { v: 'Colour/text' } } }] } }] });
  const i = (await f.getNodeByIdAsync(r.id)).findOne((n) => n.type === 'INSTANCE');
  assert.equal([i.x, i.y, i.width].join(), '10,10,20');
  assert.equal(i.constraints, undefined);
  assert.equal(i.findOne((n) => n.type === 'VECTOR').fills[0].boundVariables.color.id, 'V:Colour/text');
});

test('instance_takes_the_tree_size_and_hugs_a_slot', async () => {
  const { f, PB } = setup();
  await PB.upsertComponent(acDef);
  await PB.placeScreen(scr([{ t: 'frame', w: 'AC', comp: 'AC', sig: 'sA', w_: 60, h: 30, c: [txt('hdr')] }]), 'S');
  const i = f.page('03').findOne((n) => n.type === 'INSTANCE');
  assert.equal([i.width, i.height].join(), '60,30');
  assert.equal(i.layoutSizingVertical, 'HUG');
});

test('empty_slot_in_a_row_hugs_and_card_child_fills', async () => {
  const { f, PB } = setup();
  const rowComp = { cls: 'R2', section: 'S', slots: ['lead'], variants: [{ name: 'a', sig: 'sr2', tree: { t: 'frame', w: 'R2', comp: 'R2', sig: 'sr2', w_: 100, h: 20, layout: { dir: 'row' }, c: [{ t: 'frame', w: 'X', ...slotMark(['R2', 'lead']), w_: 5, h: 5 }, txt('t')] } }] };
  const r = await PB.upsertComponent(rowComp);
  const sl = (await f.getNodeByIdAsync(r.id)).findOne((n) => n.type === 'SLOT');
  assert.equal(sl.layoutSizingHorizontal, 'HUG');
  const card = { cls: 'Cd', section: 'S', slots: ['child'], variants: [{ name: 'a', sig: 'scd', tree: { t: 'frame', w: 'Cd', comp: 'Cd', sig: 'scd', w_: 100, h: 50, layout: { pad: [4, 8, 4, 8] }, c: [{ t: 'frame', w: 'Col', ...slotMark(['Cd', 'child']), w_: 84, h: 40 }] } }] };
  const c = await f.getNodeByIdAsync((await PB.upsertComponent(card)).id);
  assert.equal(c.layoutMode, 'VERTICAL');
  assert.equal(c.counterAxisAlignItems, 'MIN', 'stretch has no Figma twin: the child fills instead');
  assert.equal(c.findOne((n) => n.type === 'SLOT').layoutSizingHorizontal, 'FILL');
});

test('unused_slots_and_images_are_not_nested_mismatches', async () => {
  const { f, PB } = setup();
  const img = { t: 'image', w: 'CP', w_: 10, h: 10, image: 'a.png' };
  const two = { cls: 'Two', section: 'S', slots: ['a', 'b'], variants: [{ name: 'x', sig: 'sT2', tree: { t: 'frame', w: 'Two', comp: 'Two', sig: 'sT2', w_: 100, h: 20, layout: { dir: 'col' }, c: [img, txt('plain'), { t: 'frame', w: 'S1', ...slotMark(['Two', 'a']), w_: 1, h: 1 }] } }] };
  await PB.upsertComponent(two);
  const outer = { cls: 'Out2', section: 'S', slots: [], variants: [{ name: 'x', sig: 'sO2', tree: { t: 'frame', w: 'Out2', comp: 'Out2', sig: 'sO2', w_: 100, h: 20, layout: { dir: 'col' }, c: [{ t: 'frame', w: 'Two', comp: 'Two', sig: 'sT2', w_: 100, h: 20, c: [img, txt('plain')] }] } }] };
  const r = await PB.upsertComponent(outer);
  assert.deepEqual(r.stats.nestedMismatch, []);
});

test('two_classes_with_one_sig_stay_apart', async () => {
  const { f, PB } = setup();
  const mk = (cls, w) => ({ cls, section: 'S', slots: [], variants: [{ name: 'a', sig: 'same', tree: { t: 'frame', w: cls, comp: cls, sig: 'same', w_: w, h: 20, c: [] } }] });
  await PB.upsertComponent(mk('A', 10));
  await PB.upsertComponent(mk('B', 30));
  const inst = (cls, w) => ({ t: 'frame', w: cls, comp: cls, sig: 'same', w_: w, h: 20, c: [] });
  await PB.placeScreen(scr([inst('A', 10), inst('B', 30)]), 'S');
  const ms = await Promise.all(f.page('03').findAll((n) => n.type === 'INSTANCE').map((i) => i.getMainComponentAsync()));
  assert.deepEqual(ms.map((m) => m.name), ['S/A', 'S/B']);
});

test('unused_slot_is_hidden_and_a_filled_one_shows', async () => {
  const { f, PB } = setup();
  const two = { cls: 'Two3', section: 'S', slots: ['a', 'b'], variants: [{ name: 'x', sig: 'sT3', tree: { t: 'frame', w: 'Two3', comp: 'Two3', sig: 'sT3', w_: 100, h: 20, layout: { dir: 'row' }, c: [{ t: 'frame', w: 'S1', ...slotMark(['Two3', 'a']), w_: 1, h: 1 }] } }] };
  const r = await PB.upsertComponent(two);
  const sl = (await f.getNodeByIdAsync(r.id)).findAll((n) => n.type === 'SLOT');
  assert.deepEqual(sl.map((n) => [n.name, n.visible]), [['A', true], ['B', false]]);
});

test('texts_outside_textProps_keep_their_own_text', async () => {
  const { f, PB } = setup();
  const def = { ...rowDef([['a', 'sa', [ptxt('A', 'letter')]], ['b', 'sb', [ptxt('B', 'letter')]]]), textProps: [] };
  const r = await PB.upsertComponent(def);
  const set = await f.getNodeByIdAsync(r.id);
  assert.deepEqual(baseNames(set.componentPropertyDefinitions), []);
  assert.deepEqual(set.children.map((c) => c.findOne((n) => n.type === 'TEXT').characters), ['A', 'B']);
  const st = await PB.placeScreen(scr([rowInst('sb', [ptxt('Z', 'letter')])]), 'S');
  const inst = f.page('03').findOne((n) => n.type === 'INSTANCE');
  assert.equal(inst.findOne((n) => n.type === 'TEXT').characters, 'Z');
  assert.deepEqual(st.nestedMismatch, []);
});

test('hug_and_maxW_set_the_sizing', async () => {
  const { f, PB } = setup();
  const kid = (extra) => ({ t: 'frame', w: 'K', x: 0, y: 0, w_: 280, h: 20, layout: { dir: 'row' }, ...extra, c: [txt('3')] });
  await PB.placeScreen(scr([{ t: 'frame', w: 'P', x: 0, y: 0, w_: 390, h: 200, layout: { dir: 'col' }, c: [kid({ hug: 'wh' }), kid({ maxW: 640 })] }]), 'S');
  const [a, b] = f.page('03').findAll((n) => n.type === 'FRAME' && n.name === 'K');
  assert.deepEqual([a.layoutSizingHorizontal, a.layoutSizingVertical], ['HUG', 'HUG']);
  assert.deepEqual([b.layoutSizingHorizontal, b.maxWidth], ['FILL', 640]);
});

test('small_own_slot_keeps_a_sample_that_a_placed_instance_replaces', async () => {
  const { f, PB } = setup();
  const sample = (s) => ({ ...txt(s), ...slotMark(['Chip', 'lead']), x: 0, y: 0, w_: 20, h: 16 });
  const chip = (s) => ({ t: 'frame', w: 'Chip', comp: 'Chip', sig: 'sc', x: 0, y: 0, w_: 100, h: 20, layout: { dir: 'row' }, c: [sample(s)] });
  const r = await PB.upsertComponent({ cls: 'Chip', section: 'S', slots: ['lead'], variants: [{ name: 'v', sig: 'sc', tree: chip('sample') }] });
  const main = await f.getNodeByIdAsync(r.id);
  assert.equal(main.findOne((n) => n.type === 'SLOT').children[0].characters, 'sample');
  await PB.placeScreen(scr([chip('real')]), 'S');
  const sl = f.page('03').findOne((n) => n.type === 'SLOT');
  assert.deepEqual(sl.children.map((c) => c.characters), ['real']);
});

test('component_whose_root_is_an_icon_is_not_empty', async () => {
  const { f, PB } = setup();
  const root = { t: 'icon', w: 'Mark', comp: 'Mark', sig: 'sm', x: 0, y: 0, w_: 24, h: 24, icon: { cp: 58713, size: 24, color: { v: 'Colour/text' } } };
  const r = await PB.upsertComponent({ cls: 'Mark', section: 'S', slots: [], variants: [{ name: 'v', sig: 'sm', tree: root }] });
  const c = await f.getNodeByIdAsync(r.id);
  assert.equal(c.children.length, 1);
  assert.equal(r.stats.unlinked, 0);
});

// ---- task 9c step 0: names on the page, a button's words in the sidebar
test('text_property_default_is_the_most_common_sample', async () => {
  const { f, PB } = setup();
  const r = await PB.upsertComponent({ ...rowDef([['a', 'sa', [ptxt('Go', 'label')]], ['b', 'sb', [ptxt('Save', 'label')]], ['c', 'sc', [ptxt('Save', 'label')]]]), textProps: ['label'] });
  const set = await f.getNodeByIdAsync(r.id);
  assert.deepEqual(Object.values(set.componentPropertyDefinitions).map((d) => d.defaultValue), ['Save']);
});

test('arrange_titles_section_by_label_and_items_by_class', async () => {
  const f = makeFigma({ variables: [...VARS, 'Colour/textMuted', 'Colour/background'] }), PB = load(f);
  await PB.upsertComponent({ ...rowDef([['a', 'sa', [txt('x')]]]), cls: 'Roster', section: 'Feature parts/roster', textProps: [] });
  const r = (await PB.arrange({ section: 'Feature parts/roster', label: 'Admin: roster', intro: 'intro', items: [{ cls: 'Roster', doc: 'd', hint: 'A hint.' }] }));
  const sec = f.page('02').findOne((n) => n.type === 'SECTION');
  const titles = sec.children.filter((n) => n.type === 'TEXT').map((n) => n.characters);
  assert.ok(titles.includes('Admin: roster') && titles.includes('Roster') && !titles.some((t) => /Feature parts/.test(t)), titles.join('|'));
  assert.deepEqual(r.missing, []);
  assert.equal(sec.name, 'Admin: roster');
  await PB.arrange({ section: 'Feature parts/roster', label: 'Admin: roster', intro: 'i', items: [] }); // a second draw finds it by label, no second section
  assert.equal(f.page('02').findAll((n) => n.type === 'SECTION').length, 1);
});

test('real_file_section_titles_and_order', { skip: !existsSync(FINAL), timeout: 300000 }, async () => {
  const { resolveAll } = await import('../resolve.mjs');
  const { plan } = await import('./run_kit.mjs');
  const dir = mkdtempSync(join(tmpdir(), 'figma-titles-'));
  cpSync(FINAL, join(dir, 'trees'), { recursive: true });
  resolveAll(dir);
  const kit = JSON.parse(readFileSync(join(dir, 'resolved', 'kit.json'), 'utf8'));
  const p = plan(kit, {});
  for (const a of p.arranges) {
    assert.ok(a.label && !/^Feature parts\//.test(a.label), 'title of ' + a.section);
    for (const it of a.items) assert.ok(!('label' in it) && /^[A-Z]\w*$/.test(it.cls), 'item title ' + it.cls);
  }
  const feats = p.arranges.filter((a) => a.section.startsWith('Feature parts')).map((a) => a.label);
  assert.deepEqual(feats, kit.featureOrder.filter((l) => feats.includes(l)));
});

// ---- task 9c step 0b
test('gradient_runs_from_begin_to_end', () => {
  const { gradientPaint } = load(makeFigma()).pure;
  const at = (g, u, v) => { const [a, b, c] = gradientPaint(g).gradientTransform[0]; return a * u + b * v + c; };
  const stops = [[0, '#00000000'], [1, '#000000FF']];
  const down = { stops, begin: [0, -1], end: [0, 1] };
  assert.ok(Math.abs(at(down, 0.5, 0)) < 1e-9 && Math.abs(at(down, 0.5, 1) - 1) < 1e-9 && Math.abs(at(down, 0, 0.5) - 0.5) < 1e-9, 'top to bottom: position = y');
  const diag = { stops, begin: [-1, -1], end: [1, 1] };
  assert.ok(Math.abs(at(diag, 0, 0)) < 1e-9 && Math.abs(at(diag, 1, 1) - 1) < 1e-9, 'diagonal: 0 in one corner, 1 in the other');
});

test('hug_rule_explicit_fill_wins', async () => {
  const { f, PB } = setup();
  const k = (extra) => ({ t: 'frame', w: 'K', x: 0, y: 0, w_: 100, h: 20, layout: { dir: 'row' }, c: [], ...extra });
  const row = (layout, kids) => ({ t: 'frame', w: 'P', x: 0, y: 0, w_: 300, h: 100, layout, c: kids });
  await PB.placeScreen(scr([
    row({ dir: 'row' }, [k({ w: 'Exp', flex: 1, hug: 'w' })]),                     // Expanded with hug: FILL
    row({ dir: 'col', cross: 'stretch' }, [k({ w: 'Str', hug: 'w' })]),            // stretched child with hug: HUG
    row({ dir: 'col' }, [k({ w: 'Max', hug: 'w', maxW: 640 })]),                   // maxW: FILL
  ]), 'S');
  const g = (name) => f.page('03').findOne((n) => n.name === name);
  assert.equal(g('Exp').layoutSizingHorizontal, 'FILL');
  assert.equal(g('Str').layoutSizingHorizontal, 'FILL', 'cross: stretch is an explicit fill');
  assert.deepEqual([g('Max').layoutSizingHorizontal, g('Max').maxWidth], ['FILL', 640]);
});

test('hug_rule_hug_beats_guessed_fill', async () => {
  const { f, PB } = setup();
  const btn = { t: 'frame', w: 'Btn', x: 0, y: 0, w_: 280, h: 20, hug: 'w', layout: { dir: 'row' }, c: [txt('go')] };
  const rows = { t: 'frame', w: 'Rows', x: 0, y: 0, w_: 280, h: 20, layout: { dir: 'row' }, c: [txt('r')] };
  await PB.upsertComponent(acDef);
  await PB.placeScreen(scr([{ t: 'frame', w: 'AC', comp: 'AC', sig: 'sA', x: 0, y: 0, w_: 300, h: 100, c: [{ ...btn, ...slotMark(['AC', 'child']) }] },
    { t: 'frame', w: 'AC', comp: 'AC', sig: 'sA', x: 0, y: 0, w_: 300, h: 100, c: [{ ...rows, ...slotMark(['AC', 'child']) }] },
    { t: 'frame', w: 'Wide', x: 0, y: 0, w_: 300, h: 40, layout: { dir: 'col' }, c: [{ ...btn, w: 'Guess' }] }]), 'S');
  const g = (name) => f.page('03').findOne((n) => n.name === name);
  assert.equal(g('Btn').layoutSizingHorizontal, 'HUG', 'a button in a slot does not stretch');
  assert.equal(g('Rows').layoutSizingHorizontal, 'FILL', 'a row in a slot fills');
  assert.equal(g('Guess').layoutSizingHorizontal, 'HUG', 'hug beats the as-wide-as-parent guess');
});

// ---- task 9c step 1
test('what_figma_refuses_is_reported', async () => {
  const { f, PB } = setup();
  const mk = f.createFrame;
  f.createFrame = () => { const n = mk(); Object.defineProperty(n, 'maxWidth', { set() { throw new Error('no maxWidth here'); } }); return n; };
  const st = await PB.placeScreen(scr([{ t: 'frame', w: 'Col', x: 0, y: 0, w_: 300, h: 40, maxW: 640, layout: { dir: 'col' }, c: [] }]), 'S');
  assert.equal(st.refused.length, 1);
  assert.match(st.refused[0], /maxWidth on Col.*no maxWidth here/);
});

test('a version the data no longer has goes away', async () => {
  const { f, PB } = setup();
  const v = (n) => ({ name: n, sig: 's' + n, tree: { t: 'frame', w: 'Chip', comp: 'Chip', sig: 's' + n, w_: 50, h: 20, c: [] } });
  const r1 = await PB.upsertComponent({ cls: 'Chip', section: 'S', slots: [], variants: [v('a'), v('b')] });
  const r2 = await PB.upsertComponent({ cls: 'Chip', section: 'S', slots: [], variants: [v('a'), v('c')] });
  assert.equal(r2.id, r1.id);
  assert.deepEqual(r2.stats.removed, ['b']);
  const set = await f.getNodeByIdAsync(r1.id);
  assert.deepEqual(set.children.map((c) => c.name).sort(), ['a', 'c']);
});

// ---- task 9c: a list the emitter gave no layout (PageFrame's ListView) is a column
test('overlapping_or_unaligned_children_keep_free_placement', async () => {
  const { f, PB } = setup();
  const tree = { t: 'frame', w: 'Free', x: 0, y: 0, w_: 300, h: 200, c: [{ t: 'frame', w: 'A', x: 0, y: 0, w_: 100, h: 100, c: [] }, { t: 'frame', w: 'B', x: 50, y: 50, w_: 100, h: 100, c: [] }] };
  await PB.placeScreen(scr([tree]), 'S');
  assert.equal(f.page('03').findOne((n) => n.name === 'Free').layoutMode, 'NONE');
});

test('a slot instance that was not hugging keeps its height as a minimum', async () => {
  const { f, PB } = setup();
  await PB.upsertComponent(acDef);
  const inst = (extra) => ({ t: 'frame', w: 'AC', comp: 'AC', sig: 'sA', x: 0, y: 0, w_: 100, h: 500, c: [], ...extra });
  await PB.placeScreen(scr([inst({}), inst({ hug: 'h' })]), 'S');
  const [a, b] = f.page('03').findAll((n) => n.type === 'INSTANCE');
  assert.equal(a.minHeight, 500);
  assert.equal(b.minHeight, undefined);
});

test('content a wrapper puts in its inner slot is set on every placed copy', async () => {
  const { f, PB } = setup();
  await PB.upsertComponent(acDef);
  const wTree = (s) => ({ t: 'frame', w: 'W', comp: 'W', sig: 'sW', w_: 100, h: 80, c: [{ t: 'frame', w: 'AC', comp: 'AC', sig: 'sA', w_: 100, h: 80, c: [txt('hdr'), rowN(s, ['AC', 'child'])] }] });
  await PB.upsertComponent({ cls: 'W', section: 'S', slots: [], variants: [{ name: 'a', sig: 'sW', tree: wTree('first') }] });
  const st = await PB.placeScreen(scr([wTree('first'), wTree('second')]), 'S');
  const shown = f.page('03').findAll((n) => n.type === 'INSTANCE' && n.name === 'W').map((i) => i.findOne((n) => n.type === 'SLOT').children.map((c) => c.characters));
  assert.deepEqual(shown, [['first'], ['second']]);
  assert.deepEqual(st.missingSlots, []);
});

// ---- task 9e: measure, sizes, gaps, text, scroll
const T = (extra) => ({ t: 'text', w: 'Text', x: 0, y: 0, w_: 60, h: 18, text: { s: 'Got it', size: 14, weight: 400, lines: 1, color: { hex: '#000000FF' } }, ...extra });
const fr = (name, w, h, extra = {}) => ({ t: 'frame', w: name, x: 0, y: 0, w_: w, h, c: [], ...extra });
const col = (page, name) => page.findOne((n) => n.name === name);

test('measure counts the boxes, relative to the root', async () => {
  const { PB } = setup();
  const kid = fr('Round', 46, 46, { x: 10, y: 10, c: [fr('Dot', 20, 20, { x: 5, y: 5 })] });
  const st = await PB.placeScreen(scr([kid]), 'S');
  assert.deepEqual([st.measure.checked, st.measure.off], [3, 0]);
});

test('measure reports a shrunk box once, with its path', async () => {
  const { f, PB } = setup();
  // a hug the fake cannot honour is simulated by resizing after the build: wrap placeScreen's own build with a resize hook
  const tree = fr('Root', 300, 100, { c: [fr('Pill', 120, 40, { x: 10, y: 10, c: [fr('Inner', 100, 20, { x: 5, y: 5 })] })] });
  const orig = f.createFrame; let n = 0;
  f.createFrame = () => { const x = orig(); if (++n === 2) { const r = x.resize.bind(x); x.resize = (w, h) => r(20, h); } return x; }; // the 2nd frame (Pill) comes out 20 wide
  const st = await PB.placeScreen({ ...scr([]), tree }, 'S');
  assert.equal(st.measure.off, 1, 'Inner sits inside the shrunk Pill, so only Pill is the cause');
  assert.match(st.measure.first[0], /^Pill 120x40 is 20x40/);
  assert.match(st.measure.first[0], /Root\/Pill$/);
});

test('texts are measured by position and lines, not by width', async () => {
  const { f, PB } = setup();
  const orig = f.createText; // the fake has no text layout: a text is as tall as it has lines, 18 each, any width
  f.createText = () => { const x = orig(); let c = ''; Object.defineProperty(x, 'characters', { get: () => c, set: (v) => { c = v; x.height = 18 * v.split('\n').length; } }); return x; };
  const two = (lines, w) => T({ w_: w, h: 18 * lines, text: { s: 'two\nlines', size: 14, weight: 400, lines, color: { hex: '#000000FF' } } });
  assert.equal((await PB.placeScreen(scr([fr('Box', 100, 80, { c: [two(2, 60)] })]), 'S')).measure.off, 0, 'a different width is not a fault');
  const st = await PB.placeScreen({ ...scr([fr('Box', 100, 80, { c: [two(1, 60)] })]), screen: 'b' }, 'S');
  assert.equal(st.measure.off, 1);
  assert.match(st.measure.first[0], /^Text "two\nlines" 60x18 \(1 lines\) is 100x36 \(2 lines\)/);
});

test('size: explicit FILL, else HUG when in hug, else FIXED; min goes with hug', async () => {
  const { f, PB } = setup();
  const row = fr('Row', 300, 60, { layout: { dir: 'row', gap: 0 }, c: [
    fr('Fill', 50, 20, { flex: 1, c: [] }), fr('Hug', 50, 44, { hug: 'wh', min: [0, 44] }), fr('Fixed', 46, 46)] });
  await PB.placeScreen(scr([row]), 'S');
  const [a, b, c] = col(f.page('03'), 'Row').children;
  assert.equal(a.layoutSizingHorizontal, 'FILL');
  assert.deepEqual([b.minHeight, b.minWidth], [44, undefined], 'min is a minimum next to HUG');
  assert.deepEqual([c.layoutSizingHorizontal, c.width, c.height], [undefined, 46, 46], 'no hug, no fill: fixed at the app size');
});

test('a placed instance takes the tree size, hug and min', async () => {
  const { f, PB } = setup();
  await PB.upsertComponent(acDef);
  await PB.placeScreen(scr([{ t: 'frame', w: 'AC', comp: 'AC', sig: 'sA', x: 0, y: 0, w_: 80, h: 46, hug: 'h', min: [0, 44], c: [] }]), 'S');
  const inst = f.page('03').findOne((n) => n.type === 'INSTANCE' && n.name === 'AC');
  assert.deepEqual([inst.width, inst.minHeight], [80, 44]);
});

test('equal gaps are itemSpacing; different gaps are Space layers', async () => {
  const { f, PB } = setup();
  const kid = (n) => fr(n, 40, 20);
  const eq = fr('Eq', 100, 100, { layout: { dir: 'col', gap: 8 }, c: [kid('A'), kid('B'), kid('C')] });
  const ne = fr('Ne', 100, 100, { y: 100, layout: { dir: 'col', gaps: [12, 4.4] }, c: [kid('A'), kid('B'), kid('C')] });
  const sl = fr('Sl', 100, 100, { y: 200, layout: { dir: 'row', gaps: [6] }, c: [kid('A'), kid('B')] });
  for (const v of await f.variables.getLocalVariablesAsync()) if (v.name === 'Space/md') v.valuesByMode.m = 12;
  await PB.placeScreen(scr([eq, ne, sl]), 'S');
  const p = f.page('03');
  assert.deepEqual([col(p, 'Eq').itemSpacing, col(p, 'Eq').children.length], [8, 3]);
  const n = col(p, 'Ne');
  assert.deepEqual([n.itemSpacing, n.children.map((c) => c.name)], [0, ['A', 'Space 12', 'B', 'Space 4', 'C']]);
  assert.deepEqual([n.children[1].width, n.children[1].height], [1, 12], 'a column spacer is 1 wide');
  assert.equal(n.children[1].boundVariables.height.id, 'V:Space/md', 'a Spacing number is bound');
  assert.equal(n.children[3].boundVariables.height, undefined);
  assert.deepEqual([col(p, 'Sl').children[1].width, col(p, 'Sl').children[1].height], [6, 1]);
});

test('spacers are skipped when a placed widget pairs its children, and take the placement gaps', async () => {
  const { f, PB } = setup();
  const def = (gaps) => ({ cls: 'Stk', section: 'S', slots: [], variants: [{ name: 'v', sig: 'sS', tree: { t: 'frame', w: 'Stk', comp: 'Stk', sig: 'sS', w_: 100, h: 100, layout: { dir: 'col', gaps }, c: [fr('A', 40, 20), T({ y: 32, prop: 'label', text: { s: 'main', size: 14, weight: 400, lines: 1, color: { hex: '#000000FF' } } }), fr('C', 40, 20, { y: 60 })] } }] });
  await PB.upsertComponent(def([12, 8]));
  const inst = (gaps) => ({ t: 'frame', w: 'Stk', comp: 'Stk', sig: 'sS', x: 0, y: 0, w_: 100, h: 100, layout: { dir: 'col', gaps }, c: [fr('A', 40, 20), T({ y: 32, prop: 'label', text: { s: 'placed', size: 14, weight: 400, lines: 1, color: { hex: '#000000FF' } } }), fr('C', 40, 20, { y: 60 })] });
  const st = await PB.placeScreen(scr([inst([20, 3])]), 'S');
  assert.deepEqual(st.nestedMismatch, []);
  const i = f.page('03').findOne((n) => n.type === 'INSTANCE');
  assert.equal(i.findOne((n) => n.type === 'TEXT').characters, 'placed', 'the text lands on the text, not on a spacer');
  assert.deepEqual(i.children.filter((c) => /^Space \d+$/.test(c.name)).map((c) => c.height), [20, 3]);
});

test('text: one line stays one line, many lines take the app width, maxLines truncates', async () => {
  const { f, PB } = setup();
  const tx = (o) => ({ s: 'Some text here', size: 14, weight: 400, color: { hex: '#000000FF' }, ...o });
  await PB.placeScreen(scr([T({ w_: 90, h: 18, text: tx({ lines: 1 }) }), T({ w_: 90, h: 36, text: tx({ lines: 2 }) }), T({ w_: 90, h: 36, text: tx({ lines: 2, maxLines: 2, ellipsis: true }) })]), 'S');
  const [a, b, c] = f.page('03').findAll((n) => n.type === 'TEXT');
  assert.equal(a.textAutoResize, 'WIDTH_AND_HEIGHT');
  assert.deepEqual([b.textAutoResize, b.width], ['HEIGHT', 90]);
  assert.deepEqual([c.textAutoResize, c.textTruncation, c.maxLines], ['HEIGHT', 'ENDING', 2]);
});

test('spans become ranges, also after a placed text changes', async () => {
  const { f, PB } = setup();
  const spans = (s) => [{ s: s.slice(0, 2), weight: 700 }, { s: s.slice(2), color: { hex: '#FF0000FF' }, size: 20 }];
  const text = (s) => T({ prop: 'label', text: { s, size: 14, weight: 400, lines: 1, color: { hex: '#000000FF' }, spans: spans(s) } });
  const def = { cls: 'Sp', section: 'S', slots: [], textProps: ['label'], variants: [{ name: 'v', sig: 'sP', tree: { t: 'frame', w: 'Sp', comp: 'Sp', sig: 'sP', w_: 100, h: 20, layout: { dir: 'row' }, c: [text('abcd')] } }] };
  await PB.upsertComponent(def);
  await PB.placeScreen(scr([{ t: 'frame', w: 'Sp', comp: 'Sp', sig: 'sP', x: 0, y: 0, w_: 100, h: 20, c: [text('wxyz1')] }]), 'S');
  const t = f.page('03').findOne((n) => n.type === 'INSTANCE').findOne((n) => n.type === 'TEXT');
  assert.equal(t.characters, 'wxyz1');
  assert.deepEqual(t.ranges.map((r) => r.slice(0, 3).join(':')), ['font:0:2', 'size:2:5', 'fills:2:5']);
  assert.equal(t.ranges[0][3].style, 'Bold');
});

test('a scroll area is a clipped frame without auto layout, content at its true offset', async () => {
  const { f, PB } = setup();
  const tree = fr('List', 200, 100, { scroll: [0, 40], layout: { dir: 'col', gap: 4 }, c: [fr('Row1', 200, 30, { y: -40 }), fr('Row2', 200, 30, { y: -6 }), fr('Row3', 200, 30, { y: 28 })] });
  const st = await PB.placeScreen(scr([tree]), 'S');
  const l = col(f.page('03'), 'List');
  assert.deepEqual([l.layoutMode, l.clipsContent], ['NONE', true]);
  assert.deepEqual(l.children.map((c) => c.y), [-40, -6, 28]);
  assert.equal(st.measure.off, 0);
});

test('a one-line label with maxLines still grows; truncation only when filled, multi-line or cut', async () => {
  const { f, PB } = setup();
  const tx = { s: 'Label', size: 14, weight: 400, lines: 1, maxLines: 1, ellipsis: true, color: { hex: '#000000FF' } };
  const kid = (extra, over = {}) => T({ w_: 60, h: 18, text: { ...tx, ...over }, ...extra });
  const row = fr('Row', 300, 40, { layout: { dir: 'row', gap: 0 }, c: [kid({}), kid({ flex: 1 }), kid({ cut: true }), kid({}, { lines: 2 })] });
  await PB.placeScreen(scr([row]), 'S');
  const [a, b, c, d] = col(f.page('03'), 'Row').children;
  assert.equal(a.textAutoResize, 'WIDTH_AND_HEIGHT', 'a pill label grows with its text');
  assert.equal(a.textTruncation, undefined);
  for (const x of [b, c, d]) assert.deepEqual([x.textAutoResize, x.textTruncation, x.maxLines], ['HEIGHT', 'ENDING', 1]);
});

test('a scroll frame has no auto layout, its row inside keeps its own', async () => {
  const { f, PB } = setup();
  const inner = fr('Row', 400, 40, { x: -50, layout: { dir: 'row', gap: 8 }, c: [fr('Pill', 80, 40)] });
  await PB.placeScreen(scr([fr('Scroller', 200, 40, { scroll: [50, 0], layout: { dir: 'row' }, c: [inner] })]), 'S');
  const s = col(f.page('03'), 'Scroller'), r = col(f.page('03'), 'Row');
  assert.deepEqual([s.layoutMode, s.clipsContent, r.layoutMode, r.x, r.itemSpacing], ['NONE', true, 'HORIZONTAL', -50, 8]);
});

test('a text whose line height differs from the app gets the app line height', async () => {
  const { f, PB } = setup();
  await PB.placeScreen(scr([T({ w_: 60, h: 16, text: { s: 'Label', size: 11, weight: 700, lines: 1, color: { hex: '#000000FF' } } })]), 'S');
  const t = f.page('03').findAll((n) => n.type === 'TEXT')[0];
  assert.deepEqual(t.lineHeight, { unit: 'PIXELS', value: 16 }); // the fake text is 100 high, the app 16
});

test('rows put into a slot keep their true gaps: equal = itemSpacing, else Space layers', async () => {
  const { f, PB } = setup();
  await PB.upsertComponent(acDef);
  const row = (n, y) => ({ t: 'frame', w: n, x: 0, y, w_: 100, h: 20, ...slotMark(['AC', 'child']), c: [] });
  const inst = (rows) => ({ t: 'frame', w: 'AC', comp: 'AC', sig: 'sA', x: 0, y: 0, w_: 100, h: 200, c: rows });
  await PB.placeScreen(scr([inst([row('r1', 20), row('r2', 50), row('r3', 80)])]), 'S');
  const slot = () => f.page('03').findAll((n) => n.type === 'INSTANCE' && n.name === 'AC').pop().findOne((n) => n.type === 'SLOT');
  assert.deepEqual([slot().itemSpacing, slot().children.length], [10, 3]);
  await PB.placeScreen({ ...scr([inst([row('r1', 20), row('r2', 50), row('r3', 90)])]), screen: 'b' }, 'S');
  assert.deepEqual([slot().itemSpacing, slot().children.map((c) => c.name)], [0, ['r1', 'Space 10', 'r2', 'Space 20', 'r3']]);
});

test('a text bound to a property that shows its default is explained, not off', async () => {
  const { f, PB } = setup();
  const v = (sig, s, w) => ({ name: sig, sig, tree: { t: 'frame', w: 'Tag', comp: 'Tag', sig, w_: w, h: 20, hug: 'w', layout: { dir: 'row' }, c: [{ ...txt(s), prop: 'text', x: 0, y: 0, w_: w, h: 16 }] } });
  const def = { cls: 'Tag', section: 'S', slots: [], textProps: ['text'], variants: [v('s1', 'one', 30), v('s2', 'longer', 60), v('s3', 'longer', 60)] };
  const r = await PB.upsertComponent(def);
  assert.ok(r.stats.measure.explained >= 0);
  assert.equal(r.stats.measure.off, 0);
});

test('a painter over one child is an absolute layer, the child decides the size', async () => {
  const { f, PB } = setup();
  const tree = fr('Dashed', 54, 20, { hug: 'wh', c: [fr('Content', 54, 15, { y: 2.5, hug: 'wh' }), { t: 'image', w: 'CustomPaint', image: 'a.png', x: 0, y: 0, w_: 54, h: 20 }] });
  await PB.placeScreen(scr([tree]), 'S');
  const d = col(f.page('03'), 'Dashed'), img = d.children.find((c) => c.type === 'RECTANGLE');
  assert.equal(d.layoutMode, 'HORIZONTAL');
  assert.deepEqual([img.layoutPositioning, img.constraints.horizontal, img.constraints.vertical], ['ABSOLUTE', 'STRETCH', 'STRETCH']);
  assert.deepEqual([d.paddingTop, d.paddingBottom], [2.5, 2.5]);
});

test('a several-line text as wide as its column fills it, so a longer text wraps', async () => {
  const { f, PB } = setup();
  const tx = (s, lines) => ({ s, size: 12, weight: 400, lines, color: { hex: '#000000FF' } });
  const c = fr('Col', 233, 46, { layout: { dir: 'col', gap: 0 }, c: [
    T({ w_: 100, h: 18, text: { ...tx('Title', 1), maxLines: 1 } }), T({ x: 0, y: 18, w_: 233, h: 28, text: tx('Sub two lines', 2) })] });
  await PB.placeScreen(scr([c]), 'S');
  const [a, b] = col(f.page('03'), 'Col').children;
  assert.equal(b.layoutSizingHorizontal, 'FILL');
  assert.notEqual(a.layoutSizingHorizontal, 'FILL', 'the one-line title keeps its own width');
});

test('a property text in a column that fills its row wraps when the text grows', async () => {
  const { f, PB } = setup();
  const tx = { s: 'Title', size: 12, weight: 400, lines: 1, color: { hex: '#000000FF' } };
  const c = fr('Col', 233, 18, { flex: 1, layout: { dir: 'col', gap: 0 }, c: [T({ w_: 60, h: 18, prop: 'title', text: tx })] });
  await PB.placeScreen(scr([fr('Row', 300, 18, { layout: { dir: 'row', gap: 0 }, c: [c] })]), 'S');
  assert.equal(col(f.page('03'), 'Col').children[0].layoutSizingHorizontal, 'FILL');
});

test('a one-line text that may wrap fills a start column; maxLines 1 and centred columns keep auto width', async () => {
  const { f, PB } = setup();
  const tx = (m) => ({ s: 'Sub', size: 12, weight: 400, lines: 1, ...(m ? { maxLines: m } : {}), color: { hex: '#000000FF' } });
  const c = (name, layout, hug, m) => fr(name, 200, 18, { layout: { dir: 'col', gap: 0, ...layout }, hug, c: [T({ w_: 40, h: 18, text: tx(m) })] });
  await PB.placeScreen(scr([c('Start', {}), c('Centre', { cross: 'center' }), c('Hug', {}, 'w'), c('One', {}, undefined, 1), c('Two', { cross: 'stretch' }, undefined, 2)]), 'S');
  const sz = (n) => col(f.page('03'), n).children[0].layoutSizingHorizontal;
  assert.deepEqual(['Start', 'Centre', 'Hug', 'One', 'Two'].map(sz), ['FILL', undefined, undefined, undefined, 'FILL']);
  const two = col(f.page('03'), 'Two').children[0];
  assert.equal(two.textAutoResize, 'HEIGHT');
  assert.equal(two.maxLines, 2);
});

test('a wrapping row becomes layoutWrap WRAP with the row gap between lines', async () => {
  const { f, PB } = setup();
  await PB.placeScreen(scr([fr('Chips', 200, 60, { layout: { dir: 'row', gap: 8, rowGap: 12, wrap: true }, c: [txt('a'), txt('b')] })]), 'S');
  const n = col(f.page('03'), 'Chips');
  assert.deepEqual([n.layoutWrap, n.itemSpacing, n.counterAxisSpacing], ['WRAP', 8, 12]);
});

test('an empty slot is 32 high and the card round it hugs', async () => {
  const { f, PB } = setup();
  const big = JSON.parse(JSON.stringify(acDef)); big.variants[0].tree.c[1].h = 200; // a sample over 40 px high is not kept
  await PB.upsertComponent(big);
  const rg = await f.getNodeByIdAsync((await PB.upsertComponent({ ...rgDef2, variants: [{ ...rgDef2.variants[0], tree: { ...rgTree2(['a']), h: 700 } }] })).id);
  const sl = rg.findOne((n) => n.type === 'SLOT');
  assert.equal(sl.minHeight, 32);
  assert.equal(rg.layoutSizingVertical, 'HUG', 'the 700 px of the sample screen is gone');
  assert.equal(rg.findOne((n) => n.type === 'INSTANCE').layoutSizingVertical, 'HUG');
});

test('versions stand in one column: wide ones alone, small ones side by side', async () => {
  const { PB } = setup();
  const mk = (n, w) => ({ type: 'COMPONENT', width: w, height: 40, x: -24, y: 451, name: n });
  const kids = [mk('a', 400), mk('b', 100), mk('c', 100), mk('d', 350)];
  const fake = { children: kids, resizeWithoutConstraints(w, h) { this.size = [w, h]; } };
  PB.pure.gridVariants(fake);
  assert.deepEqual(kids.map((k) => [k.x, k.y]), [[24, 24], [24, 88], [148, 88], [24, 152]]);
  assert.deepEqual(fake.size, [448, 216]);
});

// ---- task 9g part F
test('F1 a component that is one picture or text keeps its layer on a placed copy', async () => {
  const { f, PB } = setup();
  const bar = { t: 'image', w: 'Bar', comp: 'Bar', sig: 'sb', x: 0, y: 0, w_: 40, h: 8, image: 'a.png' };
  await PB.upsertComponent({ cls: 'Bar', section: 'S', slots: [], variants: [{ name: 'v', sig: 'sb', tree: bar }] });
  const lab = { ...txt('Main'), comp: 'Lab', sig: 'sl', prop: 'label', x: 0, y: 0, w_: 40, h: 18 };
  await PB.upsertComponent({ cls: 'Lab', section: 'S', slots: [], textProps: ['label'], variants: [{ name: 'v', sig: 'sl', tree: lab }] });
  const st = await PB.placeScreen(scr([{ ...bar, w_: 90, h: 8 }, { ...lab, text: { ...lab.text, s: 'Placed' } }]), 'S');
  const [b, l] = f.page('03').findAll((n) => n.type === 'INSTANCE');
  assert.deepEqual(b.children.map((c) => c.visible), [undefined], 'the only layer stays');
  assert.equal(b.children[0].width, 90, 'and takes this placement size');
  assert.equal(l.children[0].visible, undefined);
  assert.deepEqual(st.nestedMismatch, []);
});

test('F2 an example in arrange gets its slot gaps and visible slots', async () => {
  const f = makeFigma({ variables: [...VARS, 'Colour/textMuted', 'Colour/background'] }), PB = load(f);
  await PB.upsertComponent(card('One'));
  const row = (s, y) => ({ ...txt(s), x: 0, y, w_: 50, h: 18, slot: [{ of: 'AppCard', f: 'child' }] });
  const ex = { t: 'frame', w: 'AppCard', comp: 'AppCard', sig: 'sig-card', x: 0, y: 0, w_: 200, h: 100, c: [txt('Hello'), row('a', 20), row('b', 50)] };
  await PB.arrange({ section: 'Cards', intro: 'i', items: [{ cls: 'AppCard', doc: 'd', example: ex }] });
  const slot = f.page('02').findOne((n) => n.name === 'Example: AppCard').findOne((n) => n.type === 'SLOT');
  assert.equal(slot.visible, true);
  assert.equal(slot.itemSpacing, 12, 'gap 50 - (20 + 18)');
  assert.deepEqual(slot.children.map((c) => c.characters), ['a', 'b']);
});

test('F4 only the textProps become properties; every other text stays on its layer', async () => {
  const { f, PB } = setup();
  const tr = (a, b, c) => [txt(a), ptxt(b, 'title'), ptxt(c, 'extra')];
  await PB.upsertComponent({ ...rowDef([['a', 'sa', tr('free', 'T', 'E')]]), textProps: ['title'] });
  await PB.placeScreen(scr([rowInst('sa', tr('free2', 'T2', 'E2'))]), 'S');
  const inst = f.page('03').findOne((n) => n.type === 'INSTANCE');
  assert.deepEqual(inst.findAll((n) => n.type === 'TEXT').map((n) => n.characters), ['free2', 'T2', 'E2']);
  assert.deepEqual(Object.keys(inst.componentProperties).map((k) => k.split('#')[0]), ['title']);
});

test('F5 HUG is not asked of a frame without auto layout', async () => {
  const { f, PB } = setup();
  const st = await PB.placeScreen(scr([fr('Stack', 100, 50, { hug: 'wh', c: [fr('In', 10, 10)] })]), 'S');
  assert.deepEqual(st.refused, []);
  const s = f.page('03').findOne((n) => n.name === 'Stack');
  assert.deepEqual([s.width, s.height], [100, 50]);
});

test('F3 the plan runs every component batch, then every arrange, then lint', async () => {
  const { plan } = await import('./run_kit.mjs');
  const comp = (cls, section) => ({ cls, section, slots: [], variants: [{ name: 'v', sig: cls, tree: { t: 'frame', w: cls, w_: 1, h: 1, c: [] } }] });
  const kit = { components: [comp('A', 'S1'), comp('B', 'S2')] };
  const p = plan(kit, {}, { limit: 10 });
  assert.deepEqual(p.order, ['lib', 'batch_0', 'batch_1', 'arrange_0', 'arrange_1', 'lint']);
});

test('a set that shrinks to one version names it Property=Value', async () => {
  const { f, PB } = setup();
  const def = (variants) => ({ cls: 'Chip', section: 'S', slots: [], variants: variants.map(([name, sig]) => ({ name, sig, tree: { t: 'frame', w: 'Chip', comp: 'Chip', sig, w_: 50, h: 20, c: [txt(name)] } })) });
  await PB.upsertComponent(def([['k=a', 'sa'], ['k=b', 'sb']]));
  const r = await PB.upsertComponent(def([['Component', 'sa']]));
  const set = await f.getNodeByIdAsync(r.id);
  assert.deepEqual(set.children.map((c) => c.name), ['Version=Default']);
});

// ---- 9g/9h library fixes
test('L1 a zero-size box keeps its other size, and an empty frame never hugs', async () => {
  const { f, PB } = setup();
  const row = fr('Row', 300, 22, { layout: { dir: 'row' }, c: [fr('Gap', 0, 22, { flex: true, hug: 'wh' }), fr('Dot', 10, 0)] });
  const st = await PB.placeScreen(scr([row]), 'S');
  const [gap, dot] = f.page('03').findOne((n) => n.name === 'Row').children;
  assert.deepEqual([gap.width, gap.height, dot.width, dot.height], [0.01, 22, 10, 0.01]);
  assert.deepEqual(st.refused, []);
});

test('L2 the offsets of a hugging row inside its box are its padding', async () => {
  const { f, PB } = setup();
  const k = (x) => fr('Cell', 32, 32, { x, y: 3 });
  await PB.placeScreen(scr([fr('Week', 300, 38, { hug: 'h', layout: { dir: 'row' }, c: [k(0), k(40)] }), fr('Wrap', 300, 38, { hug: 'h', layout: { dir: 'row', wrap: true }, c: [k(0)] })]), 'S');
  const [w, wr] = f.page('03').findAll((n) => n.name === 'Week' || n.name === 'Wrap');
  assert.deepEqual([w.paddingTop, w.paddingBottom, w.paddingLeft, w.paddingRight], [3, 3, 0, 0]);
  assert.deepEqual([wr.paddingTop, wr.paddingBottom], [0, 0], 'a wrap keeps no padding');
});

test('L3 one child in a padded box sits at the start, the centre or the end of each axis', async () => {
  const { f, PB } = setup();
  const box = (name, x, y) => fr(name, 200, 40, { layout: { pad: [4, 10, 4, 10] }, c: [{ ...txt('hi'), x, y, w_: 20, h: 16 }] });
  await PB.placeScreen(scr([box('Ba', 10, 4), box('Bb', 170, 20), box('Bc', 90, 12)]), 'S');
  const g = (n) => { const b = f.page('03').findOne((x) => x.name === n); return [b.primaryAxisAlignItems, b.counterAxisAlignItems]; };
  assert.deepEqual(g('Ba'), ['MIN', 'MIN']);
  assert.deepEqual(g('Bb'), ['MAX', 'MAX']);
  assert.deepEqual(g('Bc'), ['CENTER', 'CENTER']);
});

test('L3b an empty slot minimum does not grow a fixed box smaller than it', async () => {
  const { f, PB } = setup();
  const t = { t: 'frame', w: 'Fld', comp: 'Fld', sig: 'sf', w_: 200, h: 40, layout: { dir: 'col' }, c: [{ t: 'frame', w: 'S', slot: [{ of: 'Fld', f: 'c' }], x: 0, y: 0, w_: 100, h: 100, c: [] }] };
  const r = await PB.upsertComponent({ cls: 'Fld', section: 'S', slots: ['c'], variants: [{ name: 'a', sig: 'sf', tree: t }] });
  const c = await f.getNodeByIdAsync(r.id);
  assert.notEqual(c.layoutSizingVertical, 'HUG');
});

test('L5 one chip in a wrap row is no wrapper: it keeps its own width', async () => {
  const { f, PB } = setup();
  const chip = { cls: 'Chip', section: 'S', slots: [], variants: [{ name: 'a', sig: 'sch', tree: { t: 'frame', w: 'Chip', comp: 'Chip', sig: 'sch', w_: 60, h: 26, hug: 'w', layout: { dir: 'row', pad: [0, 10, 0, 10] }, c: [txt('Goa')] } }] };
  const row = { cls: 'Pills', section: 'S', slots: [], variants: [{ name: 'a', sig: 'sp', tree: { t: 'frame', w: 'Pills', comp: 'Pills', sig: 'sp', w_: 354, h: 26, layout: { dir: 'row', wrap: true, gap: 6 }, c: [{ t: 'frame', w: 'Chip', comp: 'Chip', sig: 'sch', x: 0, y: 0, w_: 60, h: 26, hug: 'w', layout: { dir: 'row', pad: [0, 10, 0, 10] }, c: [txt('Goa')] }] } }] };
  await PB.upsertComponent(chip);
  const m = await f.getNodeByIdAsync((await PB.upsertComponent(row)).id);
  assert.notEqual(m.findOne((n) => n.type === 'INSTANCE').layoutSizingHorizontal, 'FILL');
});

test('L5b a short one-line text that ends at its sibling fills the row', async () => {
  const { f, PB } = setup();
  const ic = (x) => ({ t: 'frame', w: 'I', x, y: 0, w_: 16, h: 16, c: [] });
  const tx = { ...txt('calc'), x: 38, y: 0, w_: 266, h: 16 }; tx.text.lines = 1;
  const row = { t: 'frame', w: 'Sb', w_: 350, h: 46, layout: { dir: 'row', gap: 8, pad: [0, 14, 0, 14] }, c: [ic(14), tx, ic(312)] };
  await PB.placeScreen(scr([row]), 'S');
  const t = f.page('03').findOne((n) => n.type === 'TEXT' && n.characters === 'calc');
  assert.equal(t.layoutSizingHorizontal, 'FILL');
});

test('L5c a text box taller than its lines keeps the font line height', async () => {
  const { f, PB } = setup();
  const t = { ...txt('Choose your discipline'), x: 0, y: 0, w_: 300, h: 812 }; t.text.lines = 2; t.text.size = 13.5;
  await PB.placeScreen(scr([{ t: 'frame', w: 'Box', w_: 300, h: 812, layout: { dir: 'col' }, c: [t] }]), 'S');
  const n = f.page('03').findOne((x) => x.type === 'TEXT' && x.characters.startsWith('Choose'));
  assert.ok(!n.lineHeight || n.lineHeight.unit === 'AUTO' || n.lineHeight.value < 100);
});

test('L9 a note in a box padded by variables is a column with the text filling, left', async () => {
  const { f, PB } = setup();
  const t = { ...txt('Grant terms moved into Roles'), x: 4, y: 8, w_: 346, h: 48 }; t.text.lines = 3;
  const box = { t: 'frame', w: 'Note', w_: 354, h: 56, hug: 'h', layout: { pad: [8, 4, 0, 4] }, c: [t] };
  await PB.placeScreen(scr([box]), 'S');
  const b = f.page('03').findOne((n) => n.name === 'Note');
  assert.equal(b.layoutMode, 'VERTICAL');
  assert.equal(f.page('03').findOne((n) => n.type === 'TEXT').layoutSizingHorizontal, 'FILL');
});

test('L8 fixedW keeps the box width and align; strike and underline are set', async () => {
  const { f, PB } = setup();
  const t = { ...txt('14 / 20'), x: 0, y: 0, w_: 80, h: 16 }; t.text.fixedW = true; t.text.align = 'right'; t.text.lines = 1; t.text.strike = true;
  await PB.placeScreen(scr([{ t: 'frame', w: 'R', w_: 100, h: 20, layout: { dir: 'row' }, c: [t] }]), 'S');
  const n = f.page('03').findOne((x) => x.type === 'TEXT');
  assert.deepEqual([n.width, n.textAlignHorizontal, n.textDecoration], [80, 'RIGHT', 'STRIKETHROUGH']);
});

test('L11 two-line titles keep maxLines 2 (truncation is set before maxLines)', async () => {
  const { f, PB } = setup();
  const t = { ...txt('A long title that needs two lines to show'), x: 0, y: 0, w_: 200, h: 34 }; Object.assign(t.text, { lines: 2, maxLines: 2, ellipsis: true });
  await PB.placeScreen(scr([{ t: 'frame', w: 'B', w_: 200, h: 34, layout: { dir: 'col', cross: 'stretch' }, c: [t] }]), 'S');
  const n = f.page('03').findOne((x) => x.type === 'TEXT');
  assert.deepEqual([n.maxLines, n.textTruncation], [2, 'ENDING']);
});

test('L12 the empty slot minimum is small enough for a 38 px card', async () => {
  const { f, PB } = setup();
  const kid = { t: 'frame', w: 'Row', slot: [{ of: 'AppCard', f: 'child' }], x: 0, y: 0, w_: 300, h: 38, c: [txt('hi')] };
  const inst = { t: 'frame', w: 'AppCard', comp: 'AppCard', sig: acDef.variants[0].sig, x: 0, y: 0, w_: 300, h: 38, c: [kid] };
  await PB.upsertComponent(acDef);
  await PB.placeScreen(scr([inst]), 'S');
  const sl = f.page('03').findOne((x) => x.type === 'SLOT');
  assert.ok(!sl || !sl.minHeight || sl.minHeight <= 32);
});

test('L13 a short left text in a wider box keeps the box and fills when its neighbours leave no room', async () => {
  const { f, PB } = setup();
  const tx = { ...txt('Owner'), x: 18, y: 10, w_: 288, h: 16 }; tx.text.lines = 1;
  await PB.placeScreen(scr([{ t: 'frame', w: 'Fld', w_: 324, h: 40, layout: { dir: 'row', pad: [0, 18, 0, 18] }, c: [tx] }]), 'S');
  const n = f.page('03').findOne((x) => x.type === 'TEXT');
  assert.equal(n.layoutSizingHorizontal, 'FILL');
  const t2 = { ...txt('Username'), x: 18, y: 10, w_: 61.8, h: 16 }; t2.text.lines = 1;
  await PB.placeScreen(scr([{ t: 'frame', w: 'Fld2', w_: 324, h: 40, layout: { dir: 'row', pad: [0, 14, 0, 14] }, c: [t2] }]), 'S');
  const b = f.page('03').findOne((x) => x.name === 'Fld2');
  assert.equal(b.primaryAxisAlignItems, 'MIN', 'a text near the start stays at the start');
});

test('L14 a slot hidden by an older draw shows again when the variant uses it', async () => {
  const { f, PB } = setup();
  const none = JSON.parse(JSON.stringify(acDef)); none.variants[0].tree.c = [txt('hdr')];
  const a = await PB.upsertComponent(none);
  assert.equal((await f.getNodeByIdAsync(a.id)).findOne((n) => n.type === 'SLOT').visible, false);
  const b = await PB.upsertComponent(acDef);
  assert.equal((await f.getNodeByIdAsync(b.id)).findOne((n) => n.type === 'SLOT').visible, true);
});

test('A a nested version swap keeps the placement padding', async () => {
  const { f, PB } = setup();
  const card = (sig, w) => ({ t: 'frame', w: 'Cd', comp: 'Cd', sig, w_: 200, h: 40, layout: { dir: 'row', pad: [5, 5, 5, 5] }, c: [txt('x')], ...w });
  await PB.upsertComponent({ cls: 'Cd', section: 'S', slots: [], variants: [{ name: 'v=a', sig: 'ca', tree: card('ca') }, { name: 'v=b', sig: 'cb', tree: card('cb') }] });
  await PB.upsertComponent({ cls: 'Rw', section: 'S', slots: [], variants: [{ name: 'a', sig: 'rw', tree: { t: 'frame', w: 'Rw', comp: 'Rw', sig: 'rw', w_: 200, h: 40, layout: { dir: 'col' }, c: [{ ...card('ca'), x: 0, y: 0 }] } }] });
  const placed = { t: 'frame', w: 'Rw', comp: 'Rw', sig: 'rw', x: 0, y: 0, w_: 200, h: 40, layout: { dir: 'col' }, c: [{ ...card('cb', { layout: { dir: 'row', pad: [9, 9, 9, 9] } }), x: 0, y: 0 }] };
  await PB.placeScreen(scr([placed]), 'S');
  const inner = f.page('03').findOne((n) => n.type === 'INSTANCE' && n.name === 'Cd');
  assert.deepEqual([inner.paddingLeft, inner.paddingTop], [9, 9]);
});

test('B a one-picture component takes the placement width, and its picture fills it', async () => {
  const { f, PB } = setup();
  const bar = (w) => ({ t: 'image', w: 'Bar', comp: 'Bar', sig: 'sb', x: 0, y: 0, w_: w, h: 5, image: 'a.png' });
  await PB.upsertComponent({ cls: 'Bar', section: 'S', slots: [], variants: [{ name: 'a', sig: 'sb', tree: bar(322) }] });
  await PB.upsertComponent({ cls: 'Cc', section: 'S', slots: [], variants: [{ name: 'a', sig: 'sc', tree: { t: 'frame', w: 'Cc', comp: 'Cc', sig: 'sc', w_: 350, h: 40, layout: { dir: 'col' }, c: [bar(322)] } }] });
  const placed = { t: 'frame', w: 'Cc', comp: 'Cc', sig: 'sc', x: 0, y: 0, w_: 680, h: 40, layout: { dir: 'col' }, c: [bar(652)] };
  await PB.placeScreen(scr([placed]), 'S');
  const b = f.page('03').findOne((n) => n.type === 'INSTANCE' && n.name === 'Bar');
  assert.deepEqual([b.width, b.children[0].width], [652, 652]);
});


test('9k 4: the picture of a one-picture main follows the instance (stretch constraints)', async () => {
  const { f, PB } = setup();
  const bar = (w) => ({ t: 'image', w: 'Bar', comp: 'Bar', sig: 'sb', x: 0, y: 0, w_: w, h: 5, image: 'a.png' });
  const r = await PB.upsertComponent({ cls: 'Bar', section: 'S', slots: [], variants: [{ name: 'a', sig: 'sb', tree: bar(322) }] });
  const main = await f.getNodeByIdAsync(r.id);
  assert.deepEqual([main.children[0].constraints.horizontal, main.children[0].constraints.vertical], ['STRETCH', 'STRETCH']);
});
