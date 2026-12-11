// Hand-written items: nothing here comes from the PDF.
import assert from 'node:assert/strict';
import { test } from 'node:test';

import { layoutText } from './layout.mjs';
import { parseTable } from './parse.mjs';

const W = 3.0;
const it = (page, col, y, text, glue) => [page, col * W, y, glue ?? text.length * W, text];
const header = (y) => [
  it(1, 0, y, 'COURSE NO'), it(1, 12, y, 'COURSE TITLE'),
  it(1, 40, y, 'L', 3), it(1, 42, y, 'P', 3), it(1, 44, y, 'U', 3), // pdf.js prints L P U apart
  it(1, 48, y, 'CREDIT'), it(1, 56, y, 'STAT'), it(1, 62, y, 'SEC'), it(1, 68, y, 'INSTRUCTOR'),
  it(1, 100, y, 'SCHEDULE'), it(1, 112, y, 'ROOM'), it(1, 120, y, 'COMPRE'), it(1, 135, y, 'MIDSEM DATE'), it(1, 150, y, 'MIDSEM TIME'),
];

test('layoutText: a header with L P U and a row with a split word and a wrapped instructor', () => {
  const items = [
    ...header(10),
    it(1, 0, 20, 'CS F111'), it(1, 12, 20, 'COMPUTER PROG'), it(1, 49, 20, '3'), it(1, 56, 20, 'L'), it(1, 62, 20, '1'),
    it(1, 68, 20, 'ABC DEF'), it(1, 100, 20, 'M W F 1'), it(1, 112, 20, 'C40', 9), [1, 112 * W + 9, 20, 3, '4'],
        it(1, 68, 30, 'Second Line'),
  ];
  const text = layoutText(items);
  assert.match(text, /C404/, 'glued fragments join without a space');
  const { rows, unparsed } = parseTable(text);
  assert.equal(unparsed.length, 0);
  assert.equal(rows.length, 1);
  assert.equal(rows[0].id, 'CS F111');
  assert.equal(rows[0].room, 'C404');
  assert.equal(rows[0].instructors.length, 1);
  assert.equal(rows[0].type, 'L');
});

test('layoutText: pages end with a form feed, in page order', () => {
  const t = layoutText([[2, 0, 5, 9, 'two'], [1, 0, 5, 9, 'one']]);
  assert.deepEqual(t.split('\f').map((s) => s.trim()), ['one', 'two', '']);
});
