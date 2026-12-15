// Pointer foundations: variables + text styles. Idempotent: everything is looked up by name.
// Run through tools/figma/build/pack.mjs, then use_figma. Source of values: tools/figma/design/tokens.json.
const T = __TOKENS__;
const made = { collections: 0, vars: 0, styles: 0 };
const hex = (h) => ({ r: parseInt(h.slice(1, 3), 16) / 255, g: parseInt(h.slice(3, 5), 16) / 255, b: parseInt(h.slice(5, 7), 16) / 255, a: h.length > 7 ? parseInt(h.slice(7, 9), 16) / 255 : 1 });
const cols = await figma.variables.getLocalVariableCollectionsAsync();
const allVars = await figma.variables.getLocalVariablesAsync();
async function col(name, modes) {
  let c = cols.find((x) => x.name === name);
  if (!c) { c = figma.variables.createVariableCollection(name); cols.push(c); made.collections++; }
  if (c.modes[0].name !== modes[0]) c.renameMode(c.modes[0].modeId, modes[0]);
  for (const m of modes.slice(1)) if (!c.modes.find((x) => x.name === m)) c.addMode(m);
  return c;
}
const modeId = (c, n) => c.modes.find((m) => m.name === n).modeId;
function vr(c, name, type, scopes, desc) {
  let v = allVars.find((x) => x.name === name && x.variableCollectionId === c.id);
  if (!v) { v = figma.variables.createVariable(name, c, type); allVars.push(v); made.vars++; }
  v.scopes = scopes; v.description = desc;
  return v;
}
const PAL = 'lib/shared/theme/palette.dart', TOK = 'lib/shared/theme/tokens.dart', SCH = 'lib/shared/theme/scheme.dart', STY = 'lib/shared/theme/style.dart';
const cap = (s) => s[0].toUpperCase() + s.slice(1);
// Scheme (Mint)
const sc = await col('Scheme', ['Mint']);
const SR = ['accent', 'hero', 'onHero', 'onHeroMuted'];
const schemeVar = {};
for (const m of ['light', 'dark']) for (const r of SR) {
  const v = vr(sc, `${m}/${r}`, 'COLOR', ['ALL_FILLS'], `Dart: ${SCH} AppScheme.mint.${m}.${r}`);
  v.setValueForMode(sc.modes[0].modeId, hex(T[m][r]));
  schemeVar[`${m}/${r}`] = v;
}
// Colour
const co = await col('Colour', ['Light', 'Dark']);
const L = modeId(co, 'Light'), Dk = modeId(co, 'Dark');
for (const [r, h] of Object.entries(T.light)) {
  const v = vr(co, `Colour/${r}`, 'COLOR', ['ALL_FILLS', 'STROKE_COLOR'], `Dart: ${PAL} AppPalette.${r}`);
  if (SR.includes(r)) {
    v.setValueForMode(L, { type: 'VARIABLE_ALIAS', id: schemeVar[`light/${r}`].id });
    v.setValueForMode(Dk, { type: 'VARIABLE_ALIAS', id: schemeVar[`dark/${r}`].id });
  } else { v.setValueForMode(L, hex(h)); v.setValueForMode(Dk, hex(T.dark[r])); }
}
for (const g of Object.keys(T.gl)) {
  const f = vr(co, `Grade/${g}/fill`, 'COLOR', ['FRAME_FILL', 'SHAPE_FILL'], `Dart: ${PAL} GradeTone for '${g === 'blank' ? '' : g}' (fill)`);
  const t = vr(co, `Grade/${g}/text`, 'COLOR', ['TEXT_FILL'], `Dart: ${PAL} GradeTone for '${g === 'blank' ? '' : g}' (ink)`);
  f.setValueForMode(L, hex(T.gl[g][0])); f.setValueForMode(Dk, hex(T.gd[g][0]));
  t.setValueForMode(L, hex(T.gl[g][1])); t.setValueForMode(Dk, hex(T.gd[g][1]));
}
for (const [n, a] of Object.entries(T.medals)) {
  const list = (n.startsWith('page') ? 'pageMedals' : 'cardMedals') + '[' + (Number(n.slice(-1)) - 1) + ']';
  [['a', a[0]], ['b', a[1]], ['c', a[2]], ['ink', a[3]]].forEach(([k, h]) => {
    if (!h) return;
    const v = vr(co, `Medal/${n}/${k}`, 'COLOR', ['ALL_FILLS'], `Dart: ${PAL} ${list} ${k === 'ink' ? 'ink' : 'gradient stop ' + k}; same in light and dark`);
    v.setValueForMode(L, hex(h)); v.setValueForMode(Dk, hex(h));
  });
}
// Style
const st = await col('Style', ['Standard']);
const S0 = st.modes[0].modeId;
for (const [k, n] of Object.entries(T.radii)) vr(st, `Radii/${k}`, 'FLOAT', ['CORNER_RADIUS'], `Dart: ${TOK} Radii.${k}; ${STY} StyleShape.${k}`).setValueForMode(S0, n);
const fam = vr(st, 'Type/family', 'STRING', ['FONT_FAMILY'], `Dart: ${TOK} TypeScale.family; ${STY} StyleType.family`);
fam.setValueForMode(S0, T.family);
const sizeVar = {};
for (const [k, s] of Object.entries(T.ts)) { sizeVar[k] = vr(st, `Type/${k}/size`, 'FLOAT', ['FONT_SIZE'], `Dart: ${TOK} TypeScale.${k} fontSize; ${STY} StyleType.${k}`); sizeVar[k].setValueForMode(S0, s[0]); }
vr(st, 'Style/density', 'FLOAT', [], `Dart: ${STY} AppStyle.density`).setValueForMode(S0, T.density);
// Scale
const sl = await col('Scale', ['Value']);
for (const [k, n] of Object.entries(T.space)) vr(sl, `Space/${k}`, 'FLOAT', ['GAP'], `Dart: ${TOK} Space.${k}`).setValueForMode(sl.modes[0].modeId, n);
for (const [k, n] of Object.entries(T.sizes)) vr(sl, `Sizes/${k}`, 'FLOAT', ['WIDTH_HEIGHT'], `Dart: ${TOK} Sizes.${k}`).setValueForMode(sl.modes[0].modeId, n);
// Device
const dv = await col('Device', ['Phone', 'Tablet', 'Desktop']);
const dsc = { width: ['WIDTH_HEIGHT', 'frame width (390/768/1440 per the design kit)'], gutter: ['GAP', `Space.gutter ${TOK}`], contentMax: ['WIDTH_HEIGHT', 'lib/shared/layout/breakpoints.dart maxContentWidth 1180, capped by the frame width'], nav: ['WIDTH_HEIGHT', `Sizes.nav ${TOK} (bottom pill); lib/shared/widgets/app_nav.dart railWidth 96 (rail)`] };
for (const [k, vals] of Object.entries(T.device)) {
  const v = vr(dv, `Device/${k}`, 'FLOAT', [dsc[k][0]], `Dart: ${dsc[k][1]}`);
  ['Phone', 'Tablet', 'Desktop'].forEach((m, i) => v.setValueForMode(modeId(dv, m), vals[i]));
}
// Text styles
const wname = { 500: 'Medium', 600: 'SemiBold', 700: 'Bold' };
const styles = await figma.getLocalTextStylesAsync();
const styleIds = {};
for (const [k, s] of Object.entries(T.ts)) {
  const fn = { family: T.family, style: wname[s[1]] };
  await figma.loadFontAsync(fn);
  let ts = styles.find((x) => x.name === `Type/${k}`);
  if (!ts) { ts = figma.createTextStyle(); ts.name = `Type/${k}`; made.styles++; }
  ts.fontName = fn; ts.fontSize = s[0];
  ts.letterSpacing = { unit: 'PIXELS', value: s[2] };
  ts.lineHeight = s[3] ? { unit: 'PERCENT', value: s[3] * 100 } : { unit: 'AUTO' };
  ts.description = `Dart: ${TOK} TypeScale.${k} (weight ${s[1]}); ${STY} StyleType.${k}`;
  ts.setBoundVariable('fontSize', sizeVar[k]);
  ts.setBoundVariable('fontFamily', fam);
  styleIds[k] = ts.id;
}
const fin = await figma.variables.getLocalVariablesAsync();
const fcols = await figma.variables.getLocalVariableCollectionsAsync();
const ex = await (async () => { try { await figma.loadFontAsync({ family: 'Montserrat', style: 'ExtraBold' }); return true; } catch (e) { return false; } })();
return { made, extraBoldLoads: ex, counts: Object.fromEntries(fcols.map((c) => [c.name, [c.modes.length, c.variableIds.length]])), totalVars: fin.length, textStyles: (await figma.getLocalTextStylesAsync()).length, collectionIds: Object.fromEntries(fcols.map((c) => [c.name, c.id])), styleIds, varIds: Object.fromEntries(fin.map((v) => [v.name, v.id.replace('VariableID:', '')])) };
