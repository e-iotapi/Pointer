// Needs resolved trees of a matcher run: SCREENS_RESOLVED=<dir> node --test run_screens.test.mjs
import test from 'node:test';
import assert from 'node:assert/strict';
import { existsSync } from 'node:fs';
import { join } from 'node:path';
import { plan, readStates, AREAS } from './run_screens.mjs';

const RES = process.env.SCREENS_RESOLVED || new URL('../../../build/figma_final/resolved', import.meta.url).pathname;
const frames = (p) => p.sections.flatMap((s) => s.frames);
const P = () => plan(RES, { commit: 'test' });

test('84 frames, unique ids and names', () => {
  const f = frames(P());
  assert.equal(f.length, 84);
  assert.equal(new Set(f.map((x) => x.id + x.device)).size, 84);
  assert.equal(new Set(f.map((x) => x.title)).size, 84);
  assert.ok(f.every((x) => x.title.split(' / ').length === 3));
});

test('Default is the first column, rows Phone, Tablet, Desktop', () => {
  for (const s of P().sections) {
    const [first] = s.frames;
    assert.equal(first.state, readStates()[s.area.id][0].name);
    assert.ok(first.state === 'default' || s.area.id === 'm_admin_home');
    assert.equal(first.x, 0);
    const col0 = s.frames.filter((f) => f.col === 0);
    assert.deepEqual(col0.map((f) => f.device), ['Phone', 'Tablet', 'Desktop']);
    assert.ok(col0[0].y < col0[1].y && col0[1].y < col0[2].y);
  }
});

test('every tree states.toml names for the five screens exists', () => {
  const st = readStates();
  for (const a of AREAS) assert.ok(st[a.id].length > 0);
  assert.equal(AREAS.reduce((n, a) => n + st[a.id].length, 0), 29); // 28 plus progress_planned
  for (const s of P().sections) assert.ok(s.frames.every((f) => f.tree && f.nodes > 1));
});

test('nothing overlaps on the page', () => {
  const boxes = [];
  for (const s of P().sections) {
    for (const f of s.frames) boxes.push([f.title, f.x, s.y + f.y, f.w, f.h]);
    for (const t of s.texts) boxes.push([t.name, t.x, s.y + t.y, t.w, 40]);
  }
  for (let i = 0; i < boxes.length; i++) for (let j = i + 1; j < boxes.length; j++) {
    const [, ax, ay, aw, ah] = boxes[i], [, bx, by, bw, bh] = boxes[j];
    assert.ok(ax + aw <= bx || bx + bw <= ax || ay + ah <= by || by + bh <= ay, `${boxes[i][0]} overlaps ${boxes[j][0]}`);
  }
});

test('a missing tree throws with its name', () => {
  assert.throws(() => plan(join(RES, 'nope'), { screens: ['more'] }), /s_more\/default\/Phone.*s_more\.default\.Phone\.json/);
  assert.ok(existsSync(RES), RES + ' missing');
});
