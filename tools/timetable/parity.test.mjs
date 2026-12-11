// The browser path (pdf.js items -> layoutText) against pdftotext -layout on the owner's sample.
// Skipped unless TT_SAMPLE_PDF is set and pdfjs-dist (TT_PDFJS, a path to pdf.mjs) and pdftotext exist.
import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { readFileSync } from 'node:fs';
import { test } from 'node:test';

import { layoutText } from './layout.mjs';
import { parseTimetable } from './parse.mjs';
import { toSchema } from './publish.mjs';

const pdf = process.env.TT_SAMPLE_PDF;
const pj = process.env.TT_PDFJS;
const skip = !pdf || !pj ? 'set TT_SAMPLE_PDF and TT_PDFJS (pdfjs-dist/legacy/build/pdf.mjs)' : false;

test('pdf.js layout text reads the sample like pdftotext', { skip }, async () => {
  const pdfjs = await import(pj);
  const doc = await pdfjs.getDocument({ data: new Uint8Array(readFileSync(pdf)), useSystemFonts: true }).promise;
  const items = [];
  for (let p = 1; p <= doc.numPages; p++) {
    const pg = await doc.getPage(p);
    const vp = pg.getViewport({ scale: 1 });
    for (const it of (await pg.getTextContent()).items) if (it.str?.trim()) items.push([p, it.transform[4], vp.height - it.transform[5], it.width, it.str]);
  }
  const conv = (t) => toSchema({ sem: '2026-1', campus: 'goa', ...parseTimetable(t, '2026-1') }, { marker: 0, publishedAt: 0 });
  const a = conv(execFileSync('pdftotext', ['-layout', pdf, '-'], { encoding: 'utf8', maxBuffer: 1 << 28 }));
  const b = conv(layoutText(items));
  assert.deepEqual(b.events, a.events);
  assert.deepEqual(b.hours, a.hours);
  assert.deepEqual(Object.keys(b.courses), Object.keys(a.courses));
  // Allowed: PHY U110 section 1, where pdftotext reads the "T" of an instructor name as a Tuesday slot.
  const differ = Object.keys(a.courses).filter((id) => JSON.stringify(a.courses[id]) !== JSON.stringify(b.courses[id]));
  assert.deepEqual(differ, ['PHY U110']);
});
