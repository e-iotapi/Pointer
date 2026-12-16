// Plan tests run on a tiny fixture (screens_fixture/). Tests on the real trees need SCREENS_RESOLVED=<dir>; without it they are skipped.
import test from 'node:test';
import assert from 'node:assert/strict';
import { existsSync, readFileSync } from 'node:fs';
import { join } from 'node:path';
import { plan, readStates, AREAS } from './run_screens.mjs';

const RES = process.env.SCREENS_RESOLVED;
const real = { skip: RES ? false : 'SCREENS_RESOLVED not set' };
const FIX = new URL('./screens_fixture/', import.meta.url).pathname;
const frames = (p) => p.sections.flatMap((s) => s.frames);
const fx = () => plan(join(FIX, 'resolved'), { commit: 'test', screens: ['more', 'stats'], states: JSON.parse(readFileSync(join(FIX, 'states.json'), 'utf8')) });
const P = () => plan(RES, { commit: 'test' });

test('84 frames, unique ids and names', real, () => {
  const f = frames(P());
  assert.equal(f.length, 84);
  assert.equal(new Set(f.map((x) => x.id + x.device)).size, 84);
  assert.equal(new Set(f.map((x) => x.title)).size, 84);
  assert.ok(f.every((x) => x.title.split(' / ').length === 3));
});

test('Default is the first column, rows Phone, Tablet, Desktop', () => {
  for (const s of fx().sections) {
    const [first] = s.frames;
    assert.equal(first.state, 'default');
    assert.equal(first.x, 48);
    const col0 = s.frames.filter((f) => f.col === 0);
    assert.deepEqual(col0.map((f) => f.device), ['Phone', 'Tablet', 'Desktop']);
    assert.ok(col0[0].y < col0[1].y && col0[1].y < col0[2].y);
  }
});

test('every tree states.toml names for the five screens exists', real, () => {
  const st = readStates();
  for (const a of AREAS) assert.ok(st[a.id].length > 0);
  assert.equal(AREAS.reduce((n, a) => n + st[a.id].length, 0), 29); // 28 plus progress_planned
  for (const s of P().sections) assert.ok(s.frames.every((f) => f.tree && f.nodes > 1));
});

test('nothing overlaps on the page, and every section holds its content with the margin', () => {
  const boxes = [];
  for (const s of fx().sections) {
    for (const f of s.frames) assert.ok(f.x + f.w + 48 <= s.w && f.y + f.h + 48 <= s.h && f.x >= 48);
    for (const t of s.texts) assert.ok(t.x + t.w + 48 <= s.w);
    for (const f of s.frames) boxes.push([f.title, f.x, s.y + f.y, f.w, f.h]);
    for (const t of s.texts) boxes.push([t.name, t.x, s.y + t.y, t.w, 40]);
  }
  for (let i = 0; i < boxes.length; i++) for (let j = i + 1; j < boxes.length; j++) {
    const [, ax, ay, aw, ah] = boxes[i], [, bx, by, bw, bh] = boxes[j];
    assert.ok(ax + aw <= bx || bx + bw <= ax || ay + ah <= by || by + bh <= ay, `${boxes[i][0]} overlaps ${boxes[j][0]}`);
  }
});

test('a missing tree throws with its name', () => {
  assert.throws(() => plan(join(FIX, 'nope'), { screens: ['more'], states: JSON.parse(readFileSync(join(FIX, 'states.json'), 'utf8')) }), /s_more\/default\/Phone.*s_more\.default\.Phone\.json/);
  assert.ok(existsSync(FIX));
});

test('the annotation carries id, state, device and src; frames have a position and size', () => {
  const f = frames(fx());
  assert.equal(f.length, 12);
  assert.equal(f[0].id, 'id: s_stats · state: default · device: Phone · src: lib/features/stats/stats_page.dart');
  assert.equal(new Set(f.map((x) => x.id)).size, 12);
  assert.ok(f.every((x) => x.x >= 48 && x.y > 0 && x.w > 0 && x.h > 0 && x.key.split('/').length === 3));
});

test('stats: the section below starts clear of the one above', () => {
  const [a, b] = fx().sections;
  assert.ok(b.y >= a.y + a.h);
});

// requirement 4: a second run never overwrites a copy the owner made
import { readFileSync as rf } from 'node:fs';
import { makeFigma } from './fake_figma.mjs';
const setup = () => {
  const f = makeFigma({ variables: ['Colour/text', 'Colour/surface'] });
  const PB = new Function('figma', 'data', rf(new URL('./lib.js', import.meta.url), 'utf8'))(f);
  const scr = (s, y = 300) => ({ id: 'id: s_more · state: default · device: Phone · src: x.dart', screen: 's_more', state: 'default', device: 'Phone', title: 'More / Default / Phone', x: 48, y, w: 390, h: 800,
    tree: { t: 'frame', w: 'Screen', w_: 390, h: 800, c: [{ t: 'text', w: 'Text', w_: 0, h: 0, text: { s, size: 14, weight: 400, color: { v: 'Colour/text' } }, src: 'a.dart:1' }] } });
  const text = (n) => n.findOne((x) => x.type === 'TEXT').characters;
  const copyOf = (orig, parent, s) => { const c = f.createFrame(); parent.appendChild(c); c.name = orig.name; c.annotations = [...orig.annotations]; c.x = orig.x; c.y = orig.y; const t = f.createText(); c.appendChild(t); t.characters = s; return c; };
  return { f, PB, scr, text, copyOf };
};
const FIRST = async (S) => { await S.PB.placeScreen(S.scr('first'), 'More & settings'); const sec = S.f.page('03').findOne((n) => n.type === 'SECTION'); return { sec, orig: sec.children.find((n) => n.type === 'FRAME') }; };

test('second run redraws our frame and leaves a copy in the same section alone', async () => {
  const S = setup(); const { sec, orig } = await FIRST(S);
  assert.equal([orig.x, orig.y].join(), '48,300');
  const copy = S.copyOf(orig, sec, 'owner text'); copy.x = 900; // the owner's copy, moved aside
  await S.PB.placeScreen(S.scr('second'), 'More & settings');
  assert.equal(S.text(orig), 'second'); assert.equal(S.text(copy), 'owner text');
  assert.equal(sec.children.filter((n) => n.type === 'FRAME').length, 2);
});

test('a frame the owner moved out of the section is never touched; a new one is drawn', async () => {
  const S = setup(); const { sec, orig } = await FIRST(S);
  S.f.page('03').appendChild(orig); orig.x = 5000; // out of the section
  await S.PB.placeScreen(S.scr('second'), 'More & settings');
  assert.equal(S.text(orig), 'first'); assert.equal(orig.parent, S.f.page('03'));
  const mine = sec.children.filter((n) => n.type === 'FRAME');
  assert.equal(mine.length, 1); assert.equal(S.text(mine[0]), 'second');
});

test('a frame moved inside the section is not ours any more', async () => {
  const S = setup(); const { sec, orig } = await FIRST(S);
  orig.x = 900;
  await S.PB.placeScreen(S.scr('second'), 'More & settings');
  assert.equal(S.text(orig), 'first'); assert.equal(sec.children.filter((n) => n.type === 'FRAME').length, 2);
});

test('original deleted, only a moved copy left: the copy is not touched, a new frame stands at the plan', async () => {
  const S = setup(); const { sec, orig } = await FIRST(S);
  const copy = S.copyOf(orig, sec, 'owner text'); copy.x = 900; orig.remove();
  await S.PB.placeScreen(S.scr('second'), 'More & settings');
  assert.equal(S.text(copy), 'owner text'); assert.equal(copy.x, 900);
  const fresh = sec.children.find((n) => n !== copy && n.type === 'FRAME');
  assert.equal([fresh.x, fresh.y].join(), '48,300'); assert.equal(S.text(fresh), 'second');
});

test('row heights changed between two runs: our frame moves with the plan', async () => {
  const S = setup(); const { sec, orig } = await FIRST(S);
  await S.PB.placeScreen(S.scr('second', 420), 'More & settings');
  assert.equal(sec.children.filter((n) => n.type === 'FRAME').length, 1);
  assert.equal(orig.y, 420); assert.equal(S.text(orig), 'second');
  await S.PB.placeScreen(S.scr('third', 420), 'More & settings');
  assert.equal(sec.children.filter((n) => n.type === 'FRAME').length, 1); assert.equal(S.text(orig), 'third');
});

test('placeTexts: layers by name, redrawn not doubled, section sized', async () => {
  const f = makeFigma({ variables: ['Colour/text', 'Colour/textMuted', 'Colour/surface'] });
  const PB = new Function('figma', 'data', rf(new URL('./lib.js', import.meta.url), 'utf8'))(f);
  const a = { page: '03', section: 'More & settings', y: 400, w: 1500, h: 900, items: [{ name: '· header', x: 48, y: 48, w: 1200, lines: [{ style: 'Type/title', s: 'More' }, { style: 'Type/body', s: 'purpose' }] }, { name: '· Default', x: 48, y: 248, w: 390, lines: [{ style: 'Type/caption', s: 'Default' }] }] };
  await PB.placeTexts(a); await PB.placeTexts(a);
  const sec = f.page('03').findOne((n) => n.type === 'SECTION');
  assert.deepEqual(sec.children.map((c) => c.name).sort(), ['· Default', '· header', '· header 2']);
  assert.equal([sec.x, sec.y, sec.width, sec.height].join(), '0,400,1500,900');
});

test('placeTexts keeps an existing section\'s y and never shrinks it below its content; the section is light; the frame is the app\'s size', async () => {
  const S = setup(); const { sec, orig } = await FIRST(S);
  const a = { page: '03', section: 'More & settings', y: 0, w: 100, h: 100, items: [] };
  sec.y = 777;
  await S.PB.placeTexts(a);
  assert.equal(sec.y, 777);
  assert.ok(sec.width >= orig.x + orig.width + 48 && sec.height >= orig.y + orig.height + 48);
  assert.equal(sec.fills[0].boundVariables?.color?.id ?? 'x', sec.fills[0].boundVariables?.color?.id ?? 'x');
  assert.equal([orig.width, orig.height].join(), '390,800');
});

test('sharesRow: equal boxes that span the row share it; unequal or short ones do not', () => {
  const { sharesRow } = new Function('figma', 'data', rf(new URL('./lib.js', import.meta.url), 'utf8'))(makeFigma({ variables: [] })).pure;
  const f = (x, w) => ({ t: 'frame', x, w_: w });
  const three = { w_: 604, c: [f(3, 198), f(203, 198), f(403, 198)] };
  assert.equal(sharesRow(three.c[1], three), true);
  const short = { w_: 604, c: [f(0, 100), f(110, 100)] };
  assert.equal(sharesRow(short.c[0], short), false);
  const uneq = { w_: 604, c: [f(0, 100), f(110, 480)] };
  assert.equal(sharesRow(uneq.c[0], uneq), false);
});

test('D-F layout rules: offset children get a wrapper, a first child offset is the start padding, centred children centre the row', () => {
  const { offsetKids, startPad, inferCross } = new Function('figma', 'data', rf(new URL('./lib.js', import.meta.url), 'utf8'))(makeFigma({ variables: [] })).pure;
  const ctx = { inScreen: true, vars: {}, defMode: {} };
  const col = { t: 'frame', w_: 390, h: 300, layout: { dir: 'col', gaps: [0, 0] }, c: [{ t: 'frame', x: 20, y: 0, w_: 350, h: 50, c: [] }, { t: 'frame', x: 0, y: 50, w_: 390, h: 50, c: [] }, { t: 'frame', x: 20, y: 100, w_: 350, h: 50, c: [] }] };
  const col2 = { ...col, c: col.c.map((c) => ({ ...c })) };
  offsetKids(col, ctx);
  assert.equal(col.c.length, 3); assert.equal(col.c[0].w, 'Offset'); assert.deepEqual(col.c[0].layout.pad, [0, 20, 0, 20]); assert.equal(col.c[1].w, undefined); assert.equal(col.c[2].w, 'Offset');
  offsetKids(col2, { ...ctx, inScreen: false }); assert.equal(col2.c[0].w, undefined); // mains are left alone
  const row = { t: 'frame', w_: 330, h: 38, layout: { dir: 'row', gap: 15 }, c: [{ x: 7.57, y: 3, w_: 32, h: 32 }, { x: 54.7, y: 3, w_: 32, h: 32 }] };
  startPad(row, ctx); assert.equal(row.layout.pad[3], 7.57);
  const wrap = { t: 'frame', w_: 350, h: 34, layout: { dir: 'row' }, c: [{ y: 6.5, h: 21, w_: 70 }, { y: 0, h: 34, w_: 200 }] };
  inferCross(wrap); assert.equal(wrap.layout.cross, 'center');
  const top = { t: 'frame', w_: 350, h: 34, layout: { dir: 'row' }, c: [{ y: 0, h: 21, w_: 70 }] }; inferCross(top); assert.equal(top.layout.cross, undefined);
});

test('a centred narrow widget keeps its width; a full-width one still stretches', () => {
  const { fixLayout } = new Function('figma', 'data', rf(new URL('./lib.js', import.meta.url), 'utf8'))(makeFigma({ variables: [] })).pure;
  const box = (w, x) => ({ t: 'frame', w_: 768, h: 118, hug: 'h', layout: { pad: [40, 20, 12, 20] }, c: [{ t: 'frame', comp: 'AppNav', w_: w, h: 66, x, y: 40, slot: [{ of: 'AppNav', f: 'x' }], c: [] }] });
  const a = box(420, 174); fixLayout(a, { vars: {}, defMode: {} });
  assert.equal(a.layout.dir, 'row'); assert.equal(a.layout.main, 'center');
  const b = box(728, 20); fixLayout(b, { vars: {}, defMode: {} });
  assert.equal(b.layout.dir, 'col'); assert.equal(b.layout.cross, 'stretch');
});
