import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import { diffRoundTrip } from './roundtrip.mjs';

const tokens = JSON.parse(fs.readFileSync(new URL('./design/tokens.json', import.meta.url), 'utf8'));
const hex = (role) => `${tokens.palette.light[role].hex}FF`.toUpperCase();

const design = { t: 'frame', name: 'root', dir: 'col', c: [
  { t: 'comp', comp: 'AppCard', w_: 300, h: 80, c: [{ t: 'text', name: 'Hello', text: 'Hello', lit: true, style: 'section', color: 'text' }] },
  { t: 'repeat', field: 'tags', of: { t: 'comp', comp: 'PillButton' } },
  { t: 'icon', icon: 'add', color: 'icon' },
] };

// As tree_emitter.dart writes it: wrappers, the kit's own insides, slot marks and hex values.
const exported = () => {
  const style = tokens.typeScale.styles.section;
  const text = { t: 'text', w: 'Text', x: 0, y: 0, w_: 60, h: 20, slot: [{ of: 'AppCard', f: 'child' }], text: { s: 'Hello', size: style.fontSize, weight: style.fontWeight, color: hex('text') } };
  const pill = () => ({ t: 'frame', w: 'PillButton', comp: 'PillButton', w_: 80, h: 36 });
  return { t: 'frame', w: 'RenderView', c: [{ t: 'frame', w: 'Column', layout: { dir: 'col' }, c: [
    { t: 'frame', w: 'AppCard', comp: 'AppCard', w_: 300, h: 80, c: [{ t: 'frame', w: 'Padding', c: [text] }] },
    pill(), pill(),
    { t: 'icon', w: 'Icon', icon: { color: hex('icon') } },
  ] }] };
};
const diff = (change, options) => {
  const e = exported();
  const column = e.c[0].c;
  change(column, column[0].c[0].c[0]);
  return diffRoundTrip(design, e, { tokens, ...options });
};

test('an export that matches has no differences', () => {
  assert.deepEqual(diff(() => {}), []);
});

test('boxes may be 2 px off, not more', () => {
  assert.deepEqual(diff(([card]) => { card.w_ = 302; card.h = 78; }), []);
  assert.deepEqual(diff(([card]) => { card.w_ = 303; }), [{ path: 'root/0:frame/0:AppCard', kind: 'box', expected: 'w 300', actual: 'w 303' }]);
  assert.deepEqual(diff(([card]) => { card.w_ = 303; }, { tolerance: 5 }), []);
});

test('structure, component, text and token differences are reported per node', () => {
  const kinds = (change) => diff(change).map((d) => d.kind);
  assert.deepEqual(kinds((column) => column.pop()), ['structure']);
  assert.deepEqual(kinds((column) => column.push({ t: 'text', text: { s: 'extra' } })), ['structure']);
  assert.deepEqual(kinds(([card]) => { card.comp = 'InkCard'; card.c[0].c[0].slot[0].of = 'InkCard'; }), ['component']);
  assert.deepEqual(kinds((_, text) => { text.text.s = 'Bye'; }), ['text']);
  assert.deepEqual(kinds((_, text) => { text.text.color = hex('textMuted'); }), ['token']);
  assert.deepEqual(kinds((_, text) => { text.text.size = 40; }), ['token']);
});
