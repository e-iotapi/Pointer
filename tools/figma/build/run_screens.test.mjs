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
test('second run redraws the original at its place and leaves the owner\'s copy alone', async () => {
  const lib = rf(new URL('./lib.js', import.meta.url), 'utf8');
  const f = makeFigma({ variables: ['Colour/text'] });
  const PB = new Function('figma', 'data', lib)(f);
  const scr = (s) => ({ id: 'id: s_more · state: default · device: Phone · src: x.dart', screen: 's_more', state: 'default', device: 'Phone', title: 'More / Default / Phone', x: 48, y: 300, w: 390, h: 800,
    tree: { t: 'frame', w: 'Screen', w_: 390, h: 800, c: [{ t: 'text', w: 'Text', w_: 0, h: 0, text: { s, size: 14, weight: 400, color: { v: 'Colour/text' } }, src: 'a.dart:1' }] } });
  await PB.placeScreen(scr('first'), 'More & settings');
  const page = f.page('03'), sec = page.findOne((n) => n.type === 'SECTION');
  const orig = sec.children.find((n) => n.type === 'FRAME');
  assert.equal([orig.x, orig.y].join(), '48,300');
  // the owner's copy: same name and annotation, other text, sits on the page where the old lookup found it first
  const copy = f.createFrame(); page.appendChild(copy);
  copy.name = orig.name; copy.annotations = [...orig.annotations]; copy.x = 48; copy.y = 300;
  const tx = f.createText(); copy.appendChild(tx); tx.characters = 'owner text';
  const text = (n) => n.findOne((x) => x.type === 'TEXT').characters;
  await PB.placeScreen(scr('second'), 'More & settings');
  assert.equal(text(orig), 'second');
  assert.equal(text(copy), 'owner text');
  assert.equal(page.findAll((n) => n.type === 'FRAME').length, 2);
  // the owner moves the original away: none at the planned place, the lowest id (the original) is redrawn
  orig.x = 900;
  await PB.placeScreen(scr('third'), 'More & settings');
  assert.equal(text(orig), 'third');
  assert.equal(text(copy), 'owner text');
  assert.equal(orig.x, 900);
});

test('placeTexts: layers by name, redrawn not doubled, section sized', async () => {
  const f = makeFigma({ variables: ['Colour/text', 'Colour/textMuted'] });
  const PB = new Function('figma', 'data', rf(new URL('./lib.js', import.meta.url), 'utf8'))(f);
  const a = { page: '03', section: 'More & settings', y: 400, w: 1500, h: 900, items: [{ name: '· header', x: 48, y: 48, w: 1200, lines: [{ style: 'Type/title', s: 'More' }, { style: 'Type/body', s: 'purpose' }] }, { name: '· Default', x: 48, y: 248, w: 390, lines: [{ style: 'Type/caption', s: 'Default' }] }] };
  await PB.placeTexts(a); await PB.placeTexts(a);
  const sec = f.page('03').findOne((n) => n.type === 'SECTION');
  assert.deepEqual(sec.children.map((c) => c.name).sort(), ['· Default', '· header', '· header 2']);
  assert.equal([sec.x, sec.y, sec.width, sec.height].join(), '0,400,1500,900');
});
