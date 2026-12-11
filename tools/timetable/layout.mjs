// Rebuilds `pdftotext -layout` style text from pdf.js text items, so parse.mjs can read a PDF in
// the browser. `items` is [[page, x, y, width, text], ...] (y measured down the page), the array
// web/index.html's readPdf returns. Pure.
export function layoutText(items, charW = 3.0, yTol = 2.5, glue = 1.2) {
  const pages = new Map();
  for (const it of items) (pages.get(it[0]) ?? pages.set(it[0], []).get(it[0])).push(it);
  const out = [];
  for (const [, list] of [...pages].sort((a, b) => a[0] - b[0])) {
    list.sort((a, b) => a[2] - b[2] || a[1] - b[1]);
    const x0 = Math.min(...list.map((i) => i[1]));
    const rows = [];
    for (const it of list) {
      const r = rows.at(-1);
      if (r && Math.abs(r.y - it[2]) <= yTol) r.its.push(it); else rows.push({ y: it[2], its: [it] });
    }
    for (const r of rows) {
      r.its.sort((a, b) => a[1] - b[1]);
      let line = '', end = -1e9;
      for (const it of r.its) {
        const col = Math.round((it[1] - x0) / charW);
        if (line && it[1] - end < glue) { /* same word: no space */ }
        else if (line.length < col) line += ' '.repeat(col - line.length);
        else if (line && !line.endsWith(' ')) line += ' ';
        line += it[4]; end = it[1] + it[3];
      }
      out.push(line.trimEnd());
    }
    out.push('\f');
  }
  return out.join('\n');
}
