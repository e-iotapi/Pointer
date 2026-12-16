import test from 'node:test';
import assert from 'node:assert/strict';
import { mkdtempSync, writeFileSync, mkdirSync, copyFileSync, readdirSync, readFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';
import { execFileSync } from 'node:child_process';
import { featureLabel, featureOrder, hintOf, plainDoc, textProps, centreSingles, collapseChains, parseStem, removeEmptyWrappers, resolveAll, resolvePair, sig, loadTokens } from './resolve.mjs';

const tokens = loadTokens();
const HERE = dirname(fileURLToPath(import.meta.url));
const F = (o) => ({ x: 0, y: 0, w_: 100, h: 40, ...o });
const frame = (o = {}) => F({ t: 'frame', w: 'Container', ...o });
const text = (s, o = {}) => F({ t: 'text', w: 'Text', text: { s, family: 'Montserrat', size: 13, weight: 500, ls: 0, color: '#17170FFF', ...o } });

test('pairs_disambiguate_equal_light_roles', () => {
  const l = frame({ fill: '#F2F2EFFF' });
  assert.equal(resolvePair(l, frame({ fill: '#262622FF' }), tokens).tree.fill.v, 'Colour/surfaceSunken');
  assert.equal(resolvePair(l, frame({ fill: '#0D0D0CFF' }), tokens).tree.fill.v, 'Colour/background');
});

test('ties_break_by_slot', () => {
  const l = frame({ fill: '#17170FFF', stroke: { c: '#17170FFF', w: 1 }, c: [text('a')] });
  const d = frame({ fill: '#F4F4EFFF', stroke: { c: '#F4F4EFFF', w: 1 }, c: [text('a', { color: '#F4F4EFFF' })] });
  const { tree, report } = resolvePair(l, d, tokens);
  assert.equal(tree.fill.v, 'Colour/inverse');
  assert.equal(tree.stroke.c.v, 'Colour/border');
  assert.equal(tree.c[0].text.color.v, 'Colour/text');
  assert.ok(report.ties >= 3);
  const w = resolvePair(frame({ fill: '#FFFFFFFF', shadow: [{ c: '#00000040', x: 0, y: 2, blur: 4, spread: 0 }] }), frame({ fill: '#1C1C1AFF' }), tokens);
  assert.equal(w.tree.fill.v, 'Colour/surfaceRaised');
  assert.equal(resolvePair(frame({ fill: '#FFFFFFFF' }), frame({ fill: '#1C1C1AFF' }), tokens).tree.fill.v, 'Colour/surface');
});

test('parse_stem_both_orders', () => {
  assert.deepEqual(parseStem('s_stats_light_390'), { screen: 's_stats', state: 'default', mode: 'light', width: 390 });
  assert.deepEqual(parseStem('sem_dark_actual_768'), { screen: 'sem_actual', state: 'default', mode: 'dark', width: 768 });
  assert.deepEqual(parseStem('s_stats__empty_dark_1280'), { screen: 's_stats', state: 'empty', mode: 'dark', width: 1280 });
});

const pill = (label, h) => frame({ comp: 'PillButton', w: 'PillButton', h, layout: { dir: 'row', gap: 8, pad: [0, 16, 0, 16] }, fill: '#1F5C4DFF', radius: [12, 12, 12, 12], c: [text(label)] });

test('sig_ignores_text_and_size', () => {
  const a = resolvePair(pill('Add', 36), pill('Add', 36), tokens).tree;
  const b = resolvePair(pill('A label of twenty eight ch', 56), pill('A label of twenty eight ch', 56), tokens).tree;
  assert.equal(a.sig, b.sig);
  assert.match(a.sig, /^[0-9a-f]{40}$/);
});

test('shape_mismatch_falls_back', () => {
  const kid = (i, fill) => frame({ y: i * 50, fill });
  const l = frame({ c: [kid(1, '#FFFFFFFF'), kid(2, '#17170FFF')] });
  const d = frame({ c: [kid(0, '#FF0000FF'), kid(1, '#1C1C1AFF'), kid(2, '#F4F4EFFF')] });
  const { tree, report } = resolvePair(l, d, tokens);
  assert.equal(tree.c[0].fill.v, 'Colour/surface');
  assert.equal(tree.c[1].fill.v, 'Colour/inverse');
  assert.ok(report.mismatch.length > 0);
  // a light child with no dark partner binds by light alone and is listed by path
  const r = resolvePair(frame({ c: [text('x'), frame({ fill: '#17170FFF' })] }), frame({ c: [text('x')] }), tokens);
  assert.ok(r.report.mismatch.includes('root/c1'));
  assert.ok(r.tree.c[1].fill.v);
});

test('slot_content_excluded_from_sig', () => {
  const card = (slot) => frame({ comp: 'AppCard', fill: '#FFFFFFFF', c: [slot] });
  const s = (n) => frame({ slot: [{ of: 'AppCard', f: 'child' }], c: Array.from({ length: n }, () => text('hi')) });
  const a = resolvePair(card(s(1)), card(s(1)), tokens).tree;
  const b = resolvePair(card(s(3)), card(s(3)), tokens).tree;
  assert.equal(a.sig, b.sig);
});

test('slot_fields_in_sig_but_not_slot_content', () => {
  const sl = (f) => frame({ slot: [{ of: 'AppCard', f }], c: [text('x')] });
  const card = (...fs) => frame({ comp: 'AppCard', c: fs.map((f) => frame({ c: [sl(f)] })) });
  const sg = (...fs) => resolvePair(card(...fs), card(...fs), tokens).tree.sig;
  assert.notEqual(sg('pinned', 'body'), sg('body'), 'a filled slot is a version');
  assert.equal(sg('body', 'body'), sg('body'));
});

test('texts_inside_a_slot_are_not_own_texts', () => {
  const dir = cliDir(['s_a_light_390'], () => frame({ w_: 400, h: 800, c: [frame({ comp: 'AppCard', props: {}, c: [text('own'), frame({ slot: [{ of: 'AppCard', f: 'child' }], c: [text('data')] })] })] }));
  const k = resolveAll(dir, { components: kitComps(), sections: kitSecs }).kit.find((c) => c.cls === 'AppCard');
  assert.deepEqual(k.textProps, ['text']);
});

test('slot_content_kept_for_builder', () => {
  const l = frame({ comp: 'AppCard', c: [frame({ slot: [{ of: 'AppCard', f: 'child' }], c: [text('kept')] })] });
  const { tree } = resolvePair(l, l, tokens);
  assert.equal(tree.c[0].c[0].text.s, 'kept');
  assert.deepEqual(tree.c[0].slot, [{ of: 'AppCard', f: 'child' }]);
});

test('binds_space_radius_type', () => {
  const l = frame({ layout: { dir: 'col', gap: 16, pad: [12, 12, 12, 7] }, radius: [12, 12, 12, 12], c: [text('t')] });
  const { tree } = resolvePair(l, l, tokens);
  assert.deepEqual(tree.layout.gap, { v: 'Space/lg' });
  assert.deepEqual(tree.layout.pad.slice(0, 2), [{ v: 'Space/md' }, { v: 'Space/md' }]);
  assert.equal(tree.layout.pad[3], 7);
  assert.deepEqual(tree.radius[0], { v: 'Radii/chip' });
  assert.equal(tree.c[0].text.style, 'Type/button');
});

test('raw_text_is_reported', () => {
  const l = frame({ c: [text('odd', { size: 17, weight: 600 }), text('odd2', { size: 17, weight: 600 }), text('ok')] });
  const { tree, report } = resolvePair(l, l, tokens);
  assert.equal(tree.c[0].text.style, undefined);
  assert.equal(tree.c[0].text.size, 17);
  assert.equal(report.rawText.length, 1);
  assert.equal(report.rawText[0].count, 2);
  assert.equal(report.rawText[0].size, 17);
});

test('repeated_feature_widget_becomes_component', () => {
  const dir = mkdtempSync(join(tmpdir(), 'resolve-'));
  mkdirSync(join(dir, 'trees'));
  for (const f of readdirSync(join(HERE, 'fixtures')).filter((x) => /_(light|dark)_\d+\.json$/.test(x))) copyFileSync(join(HERE, 'fixtures', f), join(dir, 'trees', f));
  const out = execFileSync('node', [join(HERE, 'resolve.mjs'), dir, '--components', join(HERE, 'fixtures/components.json')], { encoding: 'utf8' });
  assert.match(out, /s_home: \d+\/\d+ paints bound/);
  const r = join(dir, 'resolved');
  const kit = JSON.parse(readFileSync(join(r, 'kit.json'), 'utf8')).components;
  const row = kit.find((c) => c.cls === 'EvalRow');
  assert.equal(row.section, 'Feature parts/marks');
  assert.equal(row.kit, false);
  assert.ok(!kit.some((c) => c.cls === 'OneOff'));
  assert.ok(kit.findIndex((c) => c.cls === 'PillButton') < kit.findIndex((c) => c.cls === 'EvalRow'), 'leaf first');
  assert.equal(kit.find((c) => c.cls === 'AppCard').kit, true);
  const files = readdirSync(r).sort();
  assert.ok(files.includes('s_home.default.Phone.json') && files.includes('report.json'));
  const rep = JSON.parse(readFileSync(join(r, 'report.json'), 'utf8'));
  assert.ok(rep.screens.s_home.boundPaints > 0);
});

const cliDir = (stems, mk) => {
  const dir = mkdtempSync(join(tmpdir(), 'resolve-'));
  mkdirSync(join(dir, 'trees'));
  for (const s of stems) writeFileSync(join(dir, 'trees', `${s}.json`), JSON.stringify(mk(s)));
  return dir;
};
const sections = join(HERE, 'fixtures/sections.json');
const compsFx = join(HERE, 'fixtures/components.json');
const run = (dir) => execFileSync('node', [join(HERE, 'resolve.mjs'), dir, '--components', compsFx, '--sections', sections], { encoding: 'utf8' });
const feat = () => frame({ comp: 'EvalRow', src: 'lib/features/marks/eval_row.dart:9', c: [] });
const kitOf = (dir) => JSON.parse(readFileSync(join(dir, 'resolved/kit.json'), 'utf8')).components;

test('states_count_screens_not_sizes', () => {
  const dir = cliDir(['s_a_light_390', 's_a_light_768', 's_a_light_1280', 'kit_x_light_390', 'tpl_y_light_390'], () => frame({ w_: 400, h: 800, c: [feat()] }));
  run(dir);
  assert.ok(!kitOf(dir).some((c) => c.cls === 'EvalRow'));
  const two = cliDir(['s_a_light_390', 's_b_light_390'], () => frame({ w_: 400, h: 800, c: [feat()] }));
  run(two);
  assert.ok(kitOf(two).some((c) => c.cls === 'EvalRow'));
});

test('pad_and_gap_do_not_split_variants', () => {
  const p = (pad, gap) => frame({ comp: 'Card', layout: { dir: 'col', gap, pad: [pad, pad, pad, pad] } });
  const sg = (...a) => resolvePair(p(...a), p(...a), tokens).tree.sig;
  assert.equal(sg(18, 8), sg(20, 12));
  assert.equal(sg(18, 71.83), sg(0, 5));
});

test('raw_colour_and_radius_do_not_split_variants', () => {
  const p = (fill, r, sc) => frame({ comp: 'Card', fill, radius: [r, r, r, r], ...(sc ? { stroke: { c: sc, w: 1 } } : {}) });
  const sg = (...a) => resolvePair(p(...a), p(...a), tokens).tree.sig;
  assert.equal(sg('#123456FF', 17), sg('#654321FF', 9));
  assert.equal(sg('#123456FF', 17, '#111111FF'), sg('#123456FF', 17, '#222222FF'));
});

test('bound_colour_still_splits_variants', () => {
  const sg = (l, d, extra = {}) => resolvePair(frame({ comp: 'Card', fill: l, ...extra }), frame({ comp: 'Card', fill: d }), tokens).tree.sig;
  assert.notEqual(sg('#FFFFFFFF', '#1C1C1AFF'), sg('#F2F2EFFF', '#262622FF')); // surface vs surfaceSunken
  assert.notEqual(sg('#123456FF', '#123456FF'), sg('#FFFFFFFF', '#1C1C1AFF')); // raw vs bound
  assert.notEqual(sg('#123456FF', '#123456FF'), sg('#123456FF', '#123456FF', { stroke: { c: '#123456FF', w: 1 } }));
  assert.notEqual(sg('#123456FF', '#123456FF'), sg('#123456FF', '#123456FF', { shadow: [{ c: '#00000040', x: 0, y: 1, blur: 2, spread: 0 }] }));
});

test('report_examples_point_at_source', () => {
  const l = frame({ src: 'lib/features/a/b.dart:3', c: [frame({ fill: '#123456FF', c: [text('x', { size: 17 })] })] });
  const { report } = resolvePair(l, l, tokens, 's_a');
  assert.equal(report.rawColours[0].examples[0], 's_a:lib/features/a/b.dart:3');
  assert.equal(report.rawText[0].examples[0], 's_a:lib/features/a/b.dart:3');
});

test('kit_class_without_section_fails', () => {
  const dir = cliDir(['s_a_light_390'], () => frame({ w_: 400, h: 800, c: [frame({ comp: 'AppCard' })] }));
  const components = JSON.parse(readFileSync(compsFx, 'utf8'));
  assert.throws(() => resolveAll(dir, { components, sections: {} }), /AppCard has no section/);
  const real = JSON.parse(readFileSync(join(HERE, 'design/sections.json'), 'utf8'));
  assert.equal(real.PillButton, 'Buttons & pills');
});

// Variant names: trees hold one Btn per screen, shaped by `fill` (look) and `props` (options).
const btn = (props, fill = '#17170FFF') => frame({ comp: 'Btn', ...(props ? { props } : {}), fill, c: [text('x')] });
const variantsOf = (screens) => {
  const dir = cliDir(Object.keys(screens).map((s) => `${s}_light_390`), (st) => frame({ w_: 400, h: 800, c: screens[st.replace('_light_390', '')] }));
  const comps = { Btn: [{ file: 'lib/shared/widgets/btn.dart', doc: '', kit: true, slots: [] }] };
  return resolveAll(dir, { components: comps, sections: { Btn: 'Buttons & pills' } }).kit.find((c) => c.cls === 'Btn').variants;
};

test('variants_named_by_differing_props', () => {
  const v = variantsOf({
    s_a: [btn({ style: 'filled', icon: 'no', big: true })],
    s_b: [btn({ style: 'outlined', icon: 'no', big: true }, '#FFFFFFFF')],
    s_c: [btn({ style: 'filled', icon: 'yes', big: true }, '#17170FFF')].map((n) => ({ ...n, c: [text('x'), F({ t: 'icon', w: 'Icon', icon: { cp: 1, size: 24, color: '#17170FFF' } })] })),
  });
  const names = v.map((x) => x.name);
  assert.ok(names.includes('style=outlined, icon=no'));
  assert.ok(names.includes('style=filled, icon=yes'));
  assert.ok(names.includes('style=filled, icon=no'));
  assert.ok(v.every((x) => !x.name.includes('big')));
});

// A second text child changes the structure (a look); the fill alone would be an override, not a look.
const btn2 = (props, extra) => frame({ comp: 'Btn', ...(props ? { props } : {}), fill: '#17170FFF', c: [text('x'), ...(extra ? [F({ t: 'icon', w: 'Icon', icon: { cp: 1, size: 24, color: '#17170FFF' } })] : [])] });
test('same_props_different_look_numbered_by_use', () => {
  const p = { style: 'filled' };
  const v = variantsOf({ s_a: [btn2(p, true)], s_b: [btn2(p)], s_c: [btn2(p)] });
  assert.deepEqual(v.map((x) => x.name), ['style=filled, look=1', 'style=filled, look=2'].map((n) => n.replace('style=filled, ', '')));
  assert.deepEqual(v.map((x) => x.uses), [2, 1]);
  const none = variantsOf({ s_a: [btn2(null, true)], s_b: [btn2(null)] });
  assert.deepEqual(none.map((x) => x.name).sort(), ['look=1', 'look=2']);
});

test('single_variant_has_no_name', () => {
  const v = variantsOf({ s_a: [btn({ style: 'filled' })], s_b: [btn({ style: 'filled' })] });
  assert.equal(v.length, 1);
  assert.equal(v[0].name, '');
  assert.equal(v[0].uses, 2);
  assert.deepEqual(v[0].props, { style: 'filled' });
});

test('no_screen_names_in_variant_names', () => {
  const v = variantsOf({ s_stats: [btn({ style: 'a' })], s_more: [btn({ style: 'b' })], s_x: [btn({ style: 'b' }, '#FFFFFFFF')] });
  for (const x of v) assert.doesNotMatch(x.name, /s_stats|s_more|s_x|#\d/);
});

test('all_variants_share_the_same_keys', () => {
  const keys = (v) => v.map((x) => x.name.split(', ').map((p) => p.split('=')[0]).join(','));
  const v = variantsOf({
    s_a: [btn2({ style: 'filled' }, true)], s_b: [btn2({ style: 'filled' })], s_c: [btn2({ style: 'filled' })],
    s_d: [{ ...btn2({ style: 'outlined' }), stroke: { c: '#17170FFF', w: 1 } }],
  });
  assert.equal(new Set(keys(v)).size, 1);
  assert.equal(keys(v)[0], 'style,look');
  const m = variantsOf({ s_a: [btn2({ style: 'filled', icon: 'yes' }, true)], s_b: [btn2({ style: 'filled' })] });
  assert.ok(m.every((x) => /icon=/.test(x.name)));
  assert.ok(m.some((x) => x.name.includes('icon=no')));
});

test('many_variants_listed_in_report', () => {
  const screens = {};
  for (let i = 0; i < 9; i++) screens[`s_${i}`] = [frame({ comp: 'Btn', c: Array.from({ length: i + 1 }, (_, k) => frame({ t: k % 2 ? 'frame' : 'image', c: [text('t' + k)], layout: { dir: k % 2 ? 'row' : 'col' } })).map((x, k) => (k === 0 ? x : frame({ c: [x], layout: { dir: 'row', main: 'm' + k } }))) })];
  const dir = cliDir(Object.keys(screens).map((s) => `${s}_light_390`), (st) => frame({ w_: 400, h: 800, c: screens[st.replace('_light_390', '')] }));
  resolveAll(dir, { components: { Btn: [{ file: 'x', kit: true, slots: [] }] }, sections: { Btn: 'Buttons & pills' } });
  const rep = JSON.parse(readFileSync(join(dir, 'resolved/report.json'), 'utf8'));
  assert.equal(rep.manyVariants[0].cls, 'Btn');
  assert.equal(rep.manyVariants[0].variants, 9);
});

const kitComps = (extra = {}) => ({ AppCard: [{ file: 'lib/shared/widgets/app_card.dart', kit: true, slots: [] }], InkCard: [{ file: 'lib/shared/widgets/ink_card.dart', kit: true, slots: [] }], PageFrame: [{ file: 'lib/shared/widgets/page_header.dart', kit: true, slots: [] }], ...extra });
const kitSecs = { AppCard: 'Cards & rows', InkCard: 'Cards & rows', PageFrame: 'Templates' };
const runStems = (stems, kids, comps = kitComps()) => {
  const dir = cliDir(stems.map((s) => `${s}_light_390`), (st) => frame({ w_: 400, h: 800, c: kids(st.replace('_light_390', '')) }));
  const r = resolveAll(dir, { components: comps, sections: kitSecs });
  return { dir, ...r };
};
const part = (cls) => frame({ comp: cls, src: `lib/features/marks/${cls}.dart:1`, w_: 100, h: 40 });

test('pages_are_frames_not_components', () => {
  const full = frame({ comp: 'MorePage', w_: 400, h: 800, c: [frame({ comp: 'PageFrame', w_: 380, h: 780 })] });
  const wraps = frame({ comp: 'StatsPage', w_: 380, h: 700, c: [frame({ comp: 'PageFrame', w_: 380, h: 700 })] });
  const { dir, kit, report } = runStems(['s_a', 's_b'], () => [full, wraps]);
  assert.ok(!kit.some((c) => c.cls === 'MorePage' || c.cls === 'StatsPage'));
  assert.ok(kit.some((c) => c.cls === 'PageFrame'));
  assert.deepEqual(report.pages, ['MorePage', 'StatsPage']);
  const t = JSON.parse(readFileSync(join(dir, 'resolved/s_a.default.Phone.json'), 'utf8')).tree;
  assert.equal(t.c[0].comp, undefined);
  assert.equal(t.c[0].w, 'Container');
});

test('feature_part_needs_two_screens_or_two_uses', () => {
  const has = (r, c) => r.kit.some((k) => k.cls === c);
  const states = runStems(['s_a', 's_a__empty'], () => [part('OneScreen')]);
  assert.ok(!has(states, 'OneScreen'), 'two states of one screen do not count');
  const two = runStems(['s_a', 's_b'], () => [part('TwoScreens')]);
  assert.ok(has(two, 'TwoScreens'));
  assert.equal(two.report.featureParts, 1);
  const twice = runStems(['s_a'], () => [part('Twice'), part('Twice')]);
  assert.ok(has(twice, 'Twice'));
  const once = runStems(['s_a'], () => [part('Once')]);
  assert.ok(!has(once, 'Once'));
});

test('wrapper_component_contains_the_inner_one', () => {
  const ink = (fill) => frame({ comp: 'InkCard', w_: 300, h: 100, c: [frame({ comp: 'AppCard', w_: 300, h: 100, fill, c: [text('x')] })] });
  const { kit } = runStems(['s_a', 's_b'], (st) => [ink(st === 's_a' ? '#FFFFFFFF' : '#17170FFF')]);
  const names = kit.map((c) => c.cls);
  assert.ok(names.indexOf('AppCard') < names.indexOf('InkCard'));
  assert.equal(kit.find((c) => c.cls === 'InkCard').variants.length, 1); // inner differences stay inner
});

test('shared_widgets_are_kit_unless_pages', () => {
  const sh = (cls, o = {}) => frame({ comp: cls, src: `lib/shared/sheets/${cls}.dart:1`, w_: 100, h: 40, ...o });
  const full = frame({ comp: 'ProgrammePickPage', src: 'lib/shared/sheets/pick.dart:1', w_: 400, h: 800 });
  const { kit } = runStems(['s_a'], () => [sh('MoreCard'), full]);
  const m = kit.find((c) => c.cls === 'MoreCard');
  assert.equal(m.kit, true);
  assert.equal(m.section, 'Sheets');
  assert.ok(!kit.some((c) => c.cls === 'ProgrammePickPage'));
});

test('same_props_outer_colour_merges', () => {
  const card = (fill) => frame({ comp: 'Btn', props: { style: 'a' }, fill, c: [text('x')] });
  const v = variantsOf({ s_a: [card('#FFFFFFFF')], s_b: [card('#FFFFFFFF')], s_c: [card('#17170FFF')] });
  assert.equal(v.length, 1);
  assert.equal(v[0].uses, 3);
  assert.equal(v[0].name, '');
});

test('different_props_never_merge', () => {
  const card = (props) => frame({ comp: 'Btn', props, fill: '#FFFFFFFF', c: [text('x'), ...(props.selected ? [F({ t: 'icon', w: 'Icon', icon: { cp: 1, size: 24, color: '#17170FFF' } })] : [])] });
  const v = variantsOf({ s_a: [card({ selected: false })], s_b: [card({ selected: true })] });
  assert.equal(v.length, 2);
  assert.deepEqual(v.map((x) => x.name).sort(), ['selected=false', 'selected=true']);
});

test('empty_wrapper_layers_are_removed', () => {
  const inner = frame({ w: 'Inner', fill: '#FFFFFFFF', c: [text('x')] });
  const wrap = (c, o = {}) => frame({ w: 'Wrap', layout: { dir: 'col', pad: [0, 0, 0, 0] }, c: [c], ...o });
  const root = frame({ w_: 400, h: 800, c: [wrap(wrap(inner, { flex: 1 }), { slot: [{ of: 'AppCard', f: 'child' }] })] });
  const n = removeEmptyWrappers(root);
  assert.equal(n, 2);
  assert.equal(root.c[0].w, 'Inner');
  assert.equal(root.c[0].flex, 1);
  assert.deepEqual(root.c[0].slot, [{ of: 'AppCard', f: 'child' }]);
  // padded, painted, resized and page-named wrappers stay
  const keep = frame({ w_: 400, h: 800, c: [wrap(inner, { layout: { dir: 'col', pad: [4, 4, 4, 4] } }), wrap(inner, { fill: '#FFFFFFFF' }), wrap({ ...inner, w_: 50 }), wrap(inner, { w: 'MorePage' })] });
  assert.equal(removeEmptyWrappers(keep, new Set(['MorePage'])), 0);
});

test('same_class_chain_depth_difference_is_not_a_mismatch', () => {
  const tag = (depth, fill) => {
    let n = frame({ comp: 'TierTag', fill, c: [text('OWNER')] });
    for (let i = 1; i < depth; i++) n = frame({ w: 'TierTag', c: [n] }); // inner levels carry the class in `w` only
    n = frame({ comp: 'TierTag', w: 'TierTag', c: [n] });
    return n;
  };
  const { tree, report } = resolvePair(tag(2, '#17170FFF'), tag(3, '#F4F4EFFF'), tokens);
  assert.deepEqual(report.mismatch, []);
  assert.equal(tree.comp, 'TierTag');
  assert.equal(tree.fill.v, 'Colour/inverse');
  assert.equal(tree.c[0].text.s, 'OWNER');
});

const placed = (dir) => {
  const out = [];
  for (const f of readdirSync(join(dir, 'resolved')).filter((x) => /\.(Phone|Tablet|Desktop)\.json$/.test(x))) {
    const walk = (n) => { if (n.comp) out.push(n); (n.c ?? []).forEach(walk); };
    walk(JSON.parse(readFileSync(join(dir, 'resolved', f), 'utf8')).tree);
  }
  return out;
};

test('every_placed_sig_exists_in_the_kit', () => {
  const card = (fill, kids) => frame({ comp: 'AppCard', props: { enabled: false }, fill, c: kids });
  const { dir, kit } = runStems(['s_a', 's_b', 's_c'], (st) => [card(st === 's_c' ? '#17170FFF' : '#FFFFFFFF', [text('x')])]);
  const v = kit.find((c) => c.cls === 'AppCard').variants;
  assert.equal(v.length, 1);
  const nodes = placed(dir);
  assert.equal(nodes.length, 3);
  for (const n of nodes) assert.equal(n.sig, v[0].sig);
});

test('same_private_name_in_two_files_stays_apart', () => {
  const row = (file) => frame({ comp: '_Row', src: `lib/features/${file}.dart:3`, w_: 100, h: 40 });
  const { kit, dir } = runStems(['s_a', 's_b'], () => [row('marks/marks_page'), row('marks/marks_edit')]);
  const rows = kit.filter((c) => c.cls.startsWith('Row'));
  assert.equal(rows.length, 2);
  assert.deepEqual(rows.map((c) => c.cls).sort(), ['Row (marks_edit)', 'Row (marks_page)']);
  assert.deepEqual(new Set(rows.map((c) => c.file)).size, 2);
  assert.deepEqual(placed(dir).map((n) => n.comp).sort(), ['Row (marks_edit)', 'Row (marks_edit)', 'Row (marks_page)', 'Row (marks_page)']);
});

test('private_shared_classes_stay_inline_and_pages_skip_gallery_trees', () => {
  const inner = frame({ comp: '_RailItem', src: 'lib/shared/layout/app_nav.dart:9', w_: 100, h: 40 });
  const full = frame({ comp: 'Widget', src: 'lib/features/x/w.dart:1', w_: 400, h: 800 });
  const { kit } = runStems(['s_a', 's_b', 'kit_w_0'], (st) => (st === 'kit_w_0' ? [full] : [inner, inner]));
  assert.ok(!kit.some((c) => /RailItem/.test(c.cls)));
});

test('chain_collapse_keeps_outer_paint_and_relative_child', () => {
  const inner = frame({ w: 'Pill', x: 0, y: 0, c: [text('x')] });
  const outer = frame({ comp: 'Pill', w: 'Pill', x: 20, y: 40, stroke: { c: '#17170FFF', w: 1 }, c: [inner] });
  const c = collapseChains(outer);
  assert.equal(c.c[0].text.s, 'x');
  assert.ok(c.stroke);
  assert.equal(c.x, 20);
});

test('marked_content_is_never_folded_into_its_owner', () => {
  const inner = frame({ w: 'AppCard', slot: [{ of: 'AppCard', f: 'child' }], c: [text('x')] });
  const c = collapseChains(frame({ comp: 'AppCard', w: 'AppCard', c: [inner] }));
  assert.equal(c.c[0].slot[0].f, 'child');
  assert.equal(c.slot, undefined);
});

test('same_props_outer_frame_merges', () => {
  const sh = [{ c: '#00000040', x: 0, y: 1, blur: 2, spread: 0 }];
  const b = (o) => frame({ comp: 'Btn', props: { style: 'a' }, fill: '#FFFFFFFF', layout: { dir: 'row', gap: 4, pad: [1, 2, 3, 4], main: 'start', cross: 'center' }, c: [text('x')], ...o });
  const lay = (o) => ({ dir: 'row', gap: 9, pad: [8, 8, 8, 8], main: 'end', cross: 'start', ...o });
  const v = variantsOf({
    s_a: [b({})], s_b: [b({ stroke: { c: '#17170FFF', w: 2 } })], s_c: [b({ shadow: sh })], s_d: [b({ radius: [12, 12, 12, 12] })],
    s_e: [b({ layout: lay(), clip: true })], s_f: [b({ stroke: { c: '#123456FF', w: 1 }, shadow: sh, radius: [3, 3, 3, 3] })],
  });
  assert.equal(v.length, 1);
  assert.equal(v[0].uses, 6);
  const other = variantsOf({ s_a: [b({})], s_b: [b({ layout: lay({ dir: 'col' }) })] });
  assert.equal(other.length, 2); // direction is structure
});

test('same_look_is_one_variant', () => {
  const v = variantsOf({ s_a: [btn({ onTap: 'x', enabled: true })], s_b: [btn({ enabled: true })], s_c: [btn({ enabled: false })], s_d: [btn({ enabled: true })] });
  assert.equal(v.length, 1);
  assert.equal(v[0].uses, 4);
  assert.deepEqual(v[0].props, { enabled: true }); // props of the most used
});

test('grade_text_binds_to_the_grade_of_its_fill', () => {
  // Grade D text has the same values as Colour/behind; inside a Grade fill the grade's own text role wins.
  const t = loadTokens();
  const g = t.gradeTones;
  const gl = g.light.D, gd = g.dark.D;
  const hx = (c) => (c.hex + Math.round((c.alpha ?? 1) * 255).toString(16).padStart(2, '0')).toUpperCase();
  const mk = (p) => frame({ comp: 'GradeChip', fill: hx(p.fill), c: [text('D', { color: hx(p.text) })] });
  const r = resolvePair(mk(gl), mk(gd), t).tree;
  assert.equal(r.fill.v, 'Grade/D/fill');
  assert.equal(r.c[0].text.color.v, 'Grade/D/text');
});

test('grade_variants_are_named_by_grade', () => {
  const t = loadTokens();
  const hx = (c) => (c.hex + Math.round((c.alpha ?? 1) * 255).toString(16).padStart(2, '0')).toUpperCase();
  const chip = (gr, props) => frame({ comp: 'GradeChip', props, fill: hx(t.gradeTones.light[gr].fill), c: [text('x', { color: hx(t.gradeTones.light[gr].text) })] });
  const dir = cliDir(['s_a_light_390', 's_a_dark_390'], (st) => {
    const dark = st.includes('dark');
    const mkc = (gr, props) => { const c = chip(gr, props); if (dark) { c.fill = hx(t.gradeTones.dark[gr].fill); c.c[0].text.color = hx(t.gradeTones.dark[gr].text); } return c; };
    return frame({ w_: 400, h: 800, c: [mkc('A', { muted: false }), mkc('B', { muted: false }), mkc('blank', { muted: true })] });
  });
  const comps = { GradeChip: [{ file: 'lib/shared/widgets/gc.dart', doc: '', kit: true, slots: [] }] };
  const v = resolveAll(dir, { components: comps, sections: { GradeChip: 'Chips' } }).kit.find((c) => c.cls === 'GradeChip').variants;
  assert.deepEqual(v.map((x) => x.name).sort(), ['muted=false, grade=A', 'muted=false, grade=B', 'muted=true, grade=blank']);
});

test('grade_tie_is_settled_by_the_printed_grade', () => {
  const t = loadTokens();
  const hx = (c) => (c.hex + Math.round((c.alpha ?? 1) * 255).toString(16).padStart(2, '0')).toUpperCase();
  for (const gr of ['C-', 'E', 'NC']) {
    const mk = (m) => frame({ comp: 'GradeChip', fill: hx(t.gradeTones[m][gr].fill), c: [text(gr, { color: hx(t.gradeTones[m][gr].text) })] });
    const r = resolvePair(mk('light'), mk('dark'), t).tree;
    assert.equal(r.fill.v, `Grade/${gr}/fill`);
    assert.equal(r.c[0].text.color.v, `Grade/${gr}/text`);
  }
});

// Absolute position of every text, icon and image, in tree order.
const leaves = (n, ox = 0, oy = 0, out = []) => {
  const x = ox + (n.x ?? 0), y = oy + (n.y ?? 0);
  if (n.t === 'text' || n.t === 'icon' || n.t === 'image') out.push([x, y, n.text?.s ?? n.icon?.cp ?? n.image]);
  for (const c of n.c ?? []) leaves(c, x, y, out);
  return out;
};
test('absolute_positions_survive_the_matcher', () => {
  const wrap = frame({ w_: 32, h: 32, x: 10, y: 5, c: [frame({ x: 13.5, y: 8, w_: 5, h: 16, c: [text('1', { }) ] })] });
  wrap.c[0].c[0] = { ...wrap.c[0].c[0], x: 0, y: 0, w_: 5, h: 16 };
  const root = frame({ c: [wrap] });
  const before = leaves(root);
  removeEmptyWrappers(root);
  assert.deepEqual(leaves(root), before);

  const dir = join(HERE, '../../build/figma_final/trees');
  let files = [];
  try { files = readdirSync(dir).filter((f) => f.includes('_light_')); } catch { return; } // build/ is untracked
  for (const f of files) {
    const raw = JSON.parse(readFileSync(join(dir, f), 'utf8'));
    const want = leaves(raw);
    const { tree } = resolvePair(raw, null, tokens);
    removeEmptyWrappers(tree);
    const got = leaves(tree);
    assert.equal(got.length, want.length, f);
    got.forEach((g, i) => assert.ok(Math.abs(g[0] - want[i][0]) < 0.5 && Math.abs(g[1] - want[i][1]) < 0.5, `${f}: ${want[i][2]} ${g} vs ${want[i]}`));
  }
});

test('centred_single_child_gets_a_centring_layout', () => {
  const mk = (x, y) => frame({ w_: 32, h: 32, c: [text('1', { }), ].map((c) => ({ ...c, x, y, w_: 5, h: 16 })) });
  const a = mk(13.5, 8), b = mk(0, 0), c = mk(13.5, 2), d = frame({ w_: 32, h: 32, layout: { dir: 'col' }, c: [{ ...text('1'), x: 13.5, y: 8, w_: 5, h: 16 }] });
  for (const f of [a, b, c, d]) centreSingles(f);
  assert.deepEqual(a.layout, { dir: 'row', main: 'center', cross: 'center' });
  assert.equal(b.layout, undefined);
  assert.equal(c.layout, undefined);
  assert.equal(d.layout.dir, 'col');
});

test('feature_labels_are_plain_words_student_first_admin_last', () => {
  assert.equal(featureLabel('lib/features/semester/widgets/course_row.dart'), 'Marks & grades: semester');
  assert.equal(featureLabel('lib/admin/roster.dart'), 'Admin: roster');
  assert.equal(featureLabel('lib/admin/config_audit_log.dart'), 'Admin: config audit log');
  assert.deepEqual(featureOrder(['Admin: roster', 'Reviews', 'Marks & grades: semester', 'Tour']), ['Marks & grades: semester', 'Reviews', 'Tour', 'Admin: roster']);
});

test('hint_is_one_plain_sentence_of_at_most_90_chars', () => {
  assert.equal(plainDoc('A hairline between rows in a card, inset 13 (§3.13 `.hr`).'), 'A hairline between rows in a card, inset 13.');
  assert.equal(plainDoc('One link: [onReport] adds the Report this link path (§6).'), 'One link: onReport adds the Report this link path.');
  const h = hintOf('A long card of rows that builds only the rows on screen (docs/topics/05_ui_and_routing.md): the same rounded surface card. More.');
  assert.ok(h.length <= 90 && h.endsWith('.') && !h.includes('docs/'), h);
  assert.equal(hintOf('Short one. Second.'), 'Short one.');
  assert.equal(hintOf(''), '');
});

test('text_props_leave_out_the_only_text_that_differs_per_variant', () => {
  const v = (s, prop = 'label', more = []) => ({ tree: frame({ comp: 'X', c: [text(s), ...more].map((t, i) => (i === 0 ? { ...t, prop } : t)) }) });
  assert.deepEqual(textProps([v('A'), v('B')], 'GradeChip'), []);
  assert.deepEqual(textProps([v('A'), v('B')], 'TagBadge'), []);
  assert.deepEqual(textProps([v('A'), v('B')], 'PillButton'), ['label'], 'a button label is changed in the sidebar');
  assert.deepEqual(textProps([v('A'), v('A')]), ['label']);
  assert.deepEqual(textProps([v('A')]), ['label']);
  assert.deepEqual(textProps([v('A', 'label', [text('x')]), v('B', 'label', [text('x')])]), ['label']);
});

test('sample_comes_from_a_real_screen_at_natural_size', () => {
  const chip = (w, hug) => frame({ comp: 'AppCard', props: {}, w_: w, h: 34, ...(hug ? { hug: 'wh' } : {}), c: [text('A')] });
  const trees = { kit_chip_0: chip(350), s_a: chip(40, true) };
  const { kit } = runStems(['kit_chip_0', 's_a'], (st) => [trees[st]]);
  assert.equal(kit.find((c) => c.cls === 'AppCard').variants[0].tree.w_, 40);
  const only = runStems(['kit_chip_0', 's_a'], (st) => [chip(st === 's_a' ? 300 : 40, st !== 's_a')]);
  assert.equal(only.kit.find((c) => c.cls === 'AppCard').variants[0].tree.w_, 40, 'gallery at natural size beats a stretched real one');
});

test('sample_prefers_phone_then_gallery_then_wider_screens', () => {
  const card = (w) => frame({ comp: 'AppCard', props: {}, w_: w, h: 34, hug: 'h', c: [text('A')] });
  const pick = (stems) => {
    const dir = cliDir(stems, (st) => frame({ w_: 400, h: 800, c: [card(+st.split('_').pop() === 1280 ? 604 : st.startsWith('kit') ? 350 : 354)] }));
    return resolveAll(dir, { components: kitComps(), sections: kitSecs }).kit.find((c) => c.cls === 'AppCard').variants[0].tree.w_;
  };
  assert.equal(pick(['s_a_light_1280', 's_a_light_390', 'kit_x_0_light_390']), 354, 'real phone screen first');
  assert.equal(pick(['s_a_light_1280', 'kit_x_0_light_390']), 350, 'then the gallery');
  assert.equal(pick(['s_a_light_1280']), 604);
});

test('unnamed_texts_become_properties_only_in_the_same_place_in_every_version', () => {
  const card = (...k) => frame({ comp: 'AppCard', props: {}, w_: 300, h: 100, c: k });
  const propsOf = (r) => r.kit.find((c) => c.cls === 'AppCard');
  // the only texts, same count in every version: named text, text 2
  const same = runStems(['s_a', 's_b'], (st) => [card(text(st === 's_a' ? 'A' : 'B'), text('C'))]);
  assert.deepEqual(propsOf(same).textProps, ['text', 'text 2']);
  const t = JSON.parse(readFileSync(join(same.dir, 'resolved/s_a.default.Phone.json'), 'utf8')).tree.c[0];
  assert.deepEqual(t.c.map((x) => x.prop), ['text', 'text 2']);
  // an optional second text: no place is the same in every version
  const opt = runStems(['s_a', 's_b'], (st) => [card(text('A'), ...(st === 's_b' ? [frame({ fill: '#17170FFF', layout: { dir: 'row' }, c: [text('Tag')] })] : []))]);
  assert.deepEqual(propsOf(opt).textProps, []);
  // a text of a class that is not a component any more loses the field name it had there
  const tag = frame({ comp: '_Tag', src: 'lib/features/marks/tag.dart:1', w_: 40, h: 18, c: [{ ...text('Tag'), prop: 'text' }] });
  const demoted = runStems(['s_a', 's_b'], (st) => [card(text('A'), ...(st === 's_b' ? [tag] : []))], kitComps({ _Tag: [{ file: 'lib/features/marks/tag.dart', slots: [] }] }));
  assert.deepEqual(propsOf(demoted).textProps, []);
  const b = JSON.parse(readFileSync(join(demoted.dir, 'resolved/s_b.default.Phone.json'), 'utf8')).tree.c[0];
  assert.ok(![b, ...b.c, ...b.c.flatMap((x) => x.c ?? [])].some((x) => x.prop), 'no leftover prop');
});

test('sample_fills_the_most_slots', () => {
  const mark = (f) => frame({ slot: [{ of: 'AppCard', f }], c: [text(f)] });
  const card = (w, ...fs) => frame({ comp: 'AppCard', props: {}, w_: w, h: 100, c: fs.map(mark) });
  const dir = cliDir(['s_a_light_390', 's_a_light_1280'], (st) => frame({ w_: 400, h: 800, c: [st.endsWith('1280') ? card(604, 'child', 'footer') : card(354, 'child')] }));
  const kit = resolveAll(dir, { components: kitComps(), sections: kitSecs }).kit;
  const vs = kit.find((c) => c.cls === 'AppCard').variants;
  assert.deepEqual(vs.map((v) => v.tree.w_).sort(), [354, 604], 'a card with the footer slot is its own version');
  // the same look with other options folds into the most used one; its sample is still the fullest tree
  const card2 = (w, props, ...fs) => ({ ...card(w, ...fs), props });
  const dir2 = cliDir(['s_a_light_390', 's_b_light_390', 's_c_light_1280'], (st) => frame({ w_: 400, h: 800, c: [st.startsWith('s_c') ? card2(604, { pinned: 'yes' }, 'child', 'footer') : card2(354, { pinned: 'no' }, 'child')] }));
  const v2 = resolveAll(dir2, { components: kitComps(), sections: kitSecs }).kit.find((c) => c.cls === 'AppCard').variants;
  assert.equal(v2.length, 2);
  assert.equal(v2.find((v) => v.props.pinned === 'yes').tree.w_, 604);
});

test('wrap_gaps_are_bound_to_space_tokens', () => {
  const { tree } = resolvePair(frame({ layout: { dir: 'row', wrap: true, gap: 8, rowGap: 4 } }), null, tokens);
  assert.deepEqual([tree.layout.wrap, typeof tree.layout.gap, typeof tree.layout.rowGap], [true, 'object', 'object']);
});

test('span_colours_are_paired_and_bound_like_the_text_colour', () => {
  const mk = (c, sc) => text('a 10', { color: c, lines: 1, maxLines: 2, ellipsis: true, spans: [{ s: 'a ' }, { s: '10', weight: 700, color: sc }] });
  const { tree } = resolvePair(mk('#17170FFF', '#17170FFF'), mk('#F4F4EFFF', '#F4F4EFFF'), tokens);
  assert.equal(tree.text.spans[1].color.v, 'Colour/text');
  assert.deepEqual([tree.text.lines, tree.text.maxLines, tree.text.ellipsis], [1, 2, true]);
  assert.equal(tree.text.spans[0].color, undefined);
  assert.equal(resolvePair(mk('#17170FFF', '#123456FF'), null, tokens).tree.text.spans[1].color.hex, '#123456FF');
});

test('wrappers that carry a minimum, gaps, a fixed size or a scroll row stay', () => {
  const inner = (o = {}) => frame({ w: 'Inner', fill: '#FFFFFFFF', c: [text('x')], ...o });
  const wrap = (c, o = {}) => frame({ w: 'Wrap', layout: { dir: 'col' }, c: [c], ...o });
  const root = (...k) => frame({ w_: 400, h: 800, c: k });
  // plain wrapper: still folded
  assert.equal(removeEmptyWrappers(root(wrap(inner()))), 1);
  // min, gaps
  assert.equal(removeEmptyWrappers(root(wrap(inner(), { min: [0, 40] }))), 0);
  assert.equal(removeEmptyWrappers(root(wrap(inner(), { layout: { dir: 'row', gaps: [4, 8] } }))), 0);
  // the wrapper is a fixed size on an axis where the child hugs: folding would let the box shrink
  assert.equal(removeEmptyWrappers(root(wrap(inner({ hug: 'h' })))), 0);
  assert.equal(removeEmptyWrappers(root(wrap(inner({ hug: 'h' }), { hug: 'wh' }))), 1);
  // the row inside a scroll frame is kept
  const sc = frame({ w: 'Scroll', clip: true, scroll: [40, 0], c: [wrap(inner(), { w: 'ScrollContent' })] });
  assert.equal(removeEmptyWrappers(root(sc)), 0);
  assert.equal(centreSingles(root(frame({ scroll: [4, 0], w_: 100, h: 40, c: [frame({ x: 28, y: 0, w_: 40, h: 40 })] }))), 0);
});

test('text and layout fields pass through and stay out of the signature', () => {
  const mk = (o) => frame({ comp: 'Btn', layout: { dir: 'row', gaps: [3, 9] }, hug: 'wh', min: [0, 36], c: [text('x', o)] });
  const a = resolvePair(mk({ lines: 1 }), null, tokens).tree, b = resolvePair(mk({ lines: 3, cut: true, maxLines: 3, ellipsis: true }), null, tokens).tree;
  assert.deepEqual([a.hug, a.min, a.layout.gaps], ['wh', [0, 36], [3, 9]]);
  assert.equal(b.c[0].text.cut, true);
  assert.equal(a.sig, b.sig);
});

test('sample_has_the_most_own_boxes', () => {
  const box = (w) => frame({ comp: 'AppCard', props: {}, w_: w, h: 100, c: [text('a'), text('b')] });
  const small = (w) => frame({ comp: 'AppCard', props: {}, w_: w, h: 100, c: [text('a')] });
  const dir = cliDir(['s_a_light_390', 's_a_light_1280'], (st) => frame({ w_: 400, h: 800, c: [st.endsWith('1280') ? box(604) : small(354)] }));
  const vs = resolveAll(dir, { components: kitComps(), sections: kitSecs }).kit.find((c) => c.cls === 'AppCard').variants;
  assert.equal(vs[0].tree.c.length, 2, 'the tree with more own boxes wins over the phone');
});
