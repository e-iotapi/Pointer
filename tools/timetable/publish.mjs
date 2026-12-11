// The published timetable shape and its chunks. Pure: no Node imports, so the admin
// Timetable page can run the same file in the browser (web/tt/).
import { titleCase } from './plan.mjs';

export const CHUNK_BYTES = 900_000;

// ---- schema (docs/topics/02_data_sync_and_hive.md) ----------------------------------------

const DAYNO = { M: 1, T: 2, W: 3, TH: 4, F: 5, S: 6 };
const mins = (hhmm) => Number(hhmm.slice(0, 2)) * 60 + Number(hhmm.slice(3, 5));
const span = (a, b) => [mins(a), mins(b)];

/** The parser's output in the published shape: day numbers, minutes, section type L/T/P only. */
export function toSchema(out, { marker, publishedAt }) {
  const part = out.sem.endsWith('-2') ? 'sem2' : 'sem1';
  const courses = {};
  for (const [id, c] of Object.entries(out.courses)) {
    const sec = c.sections.filter((x) => 'LTP'.includes(x.type)).map((x) => {
      // Only the instructor-in-charge is published; assistants are never listed.
      const ic = x.instructors.filter((i) => i.ic);
      const o = {
        ty: x.type, no: x.no,
        // The PDF prints the IC in capitals: show it as a name.
        prof: ic.map((i) => (/[a-z]/.test(i.name) ? i.name : titleCase(i.name))),
        slots: x.slots.map((sl) => ({ d: DAYNO[sl.day], s: mins(sl.start), e: mins(sl.end) })),
      };
      if (ic.some((i) => i.prof)) o.profIds = ic.map((i) => i.prof ?? '');
      if (x.room) o.room = x.room;
      return o;
    });
    const r = { t: c.title, sec };
    if (c.compre) r.compre = { d: c.compre.date, slot: c.compre.session, s: mins(c.compre.start), e: mins(c.compre.end) };
    if (c.midsem?.start) r.mid = { d: c.midsem.date, s: mins(c.midsem.start), e: mins(c.midsem.end) };
    courses[id] = r;
  }
  return {
    v: 1, campus: out.campus, sem: out.sem, publishedAt, marker,
    hours: Object.fromEntries(Object.entries(out.hours.periods).map(([k, v]) => [k, span(...v)])),
    examSlots: Object.fromEntries(Object.entries(out.hours.compre).map(([k, v]) => [k, span(...v)])),
    events: out.events.filter((e) => e.part === part).map((e) => {
      const o = { from: e.date, title: e.title, kind: e.kind };
      if (e.end && e.end !== e.date) o.to = e.end;
      return o;
    }),
    courses,
  };
}

// ---- chunks ---------------------------------------------------------------

/** Courses grouped by id prefix ("BIO"), packed in order into chunks under maxBytes of JSON each. */
export function packChunks(courses, maxBytes = CHUNK_BYTES) {
  const groups = new Map();
  for (const [id, c] of Object.entries(courses)) {
    const p = id.split(' ')[0];
    if (!groups.has(p)) groups.set(p, {});
    groups.get(p)[id] = c;
  }
  const size = (o) => new TextEncoder().encode(JSON.stringify(o)).length;
  const chunks = [];
  let cur = {};
  const flush = () => {
    if (Object.keys(cur).length) chunks.push(cur);
    cur = {};
  };
  for (const g of [...groups.keys()].sort().map((k) => groups.get(k))) {
    if (size({ ...cur, ...g }) <= maxBytes) { Object.assign(cur, g); continue; }
    flush();
    if (size(g) <= maxBytes) { cur = { ...g }; continue; }
    // One prefix alone is too big: split it course by course.
    for (const [id, c] of Object.entries(g)) {
      if (size({ ...cur, [id]: c }) > maxBytes) flush();
      cur[id] = c;
    }
  }
  flush();
  return chunks;
}
