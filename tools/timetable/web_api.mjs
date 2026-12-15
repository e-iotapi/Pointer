// The only file the admin Timetable page imports (served as web/tt/web_api.mjs). JSON strings in
// and out; never throws.
import { layoutText } from './layout.mjs';
import { parseTimetable } from './parse.mjs';
import { packChunks, toSchema } from './publish.mjs';
import { carryProfIds, checkTimetable } from './checks.mjs';

const hint = (text) => {
  const s = /(FIRST|SECOND)\s+SEMESTER\s+(\d{4})/i.exec(text);
  const c = /(GOA|HYDERABAD|PILANI|DUBAI)\s+CAMPUS/i.exec(text);
  return { campus: c ? c[1].toLowerCase() : null, sem: s ? `${s[2]}-${/first/i.test(s[1]) ? 1 : 2}` : null };
};
const cover = (text) => hint(text.split('\f')[0]);
const itemsOf = (json) => {
  const v = JSON.parse(json);
  return Array.isArray(v) ? v : v.items;
};

export function semOf(itemsJson) {
  try { return JSON.stringify(cover(layoutText(itemsOf(itemsJson))).sem); } catch { return 'null'; }
}

/** Re-packs a course map (after rows were entered by hand) into chunks under the byte limit. */
export function pack(coursesJson) {
  try { return JSON.stringify({ ok: true, chunks: packChunks(JSON.parse(coursesJson)) }); } catch (e) { return JSON.stringify({ ok: false, error: String((e && e.message) || e) }); }
}

/** Re-runs the checks on an edited doc (the admin fixed sections before publishing). */
export function recheck(docJson, campus, sem, liveJson, catalogIdsJson, pdfJson, conflictsJson) {
  try {
    const doc = JSON.parse(docJson);
    const live = liveJson ? JSON.parse(liveJson) : null;
    const report = checkTimetable({ doc, live, liveSem: live?.sem ?? null, catalogIds: new Set(JSON.parse(catalogIdsJson || '[]')), campus, sem, pdf: JSON.parse(pdfJson || '{}'), conflicts: JSON.parse(conflictsJson || '[]') });
    return JSON.stringify({ ok: true, report });
  } catch (e) {
    return JSON.stringify({ ok: false, error: String((e && e.message) || e) });
  }
}

export function extract(itemsJson, campus, sem, liveJson, catalogIdsJson) {
  try {
    const text = layoutText(itemsOf(itemsJson));
    const pdf = cover(text);
    const parsed = parseTimetable(text, sem);
    const live = liveJson ? JSON.parse(liveJson) : null;
    const doc = toSchema({ sem, campus, ...parsed }, { marker: 0, publishedAt: 0 });
    if (live) carryProfIds(doc, live);
    const chunks = packChunks(doc.courses);
    const catalogIds = new Set(catalogIdsJson ? JSON.parse(catalogIdsJson) : []);
    const report = checkTimetable({ doc, live, liveSem: live?.sem ?? null, catalogIds, campus, sem, pdf, unparsed: parsed.unparsed, conflicts: parsed.conflicts });
    const secs = Object.values(doc.courses).reduce((n, c) => n + c.sec.length, 0);
    return JSON.stringify({
      ok: true, pdf, doc, chunks,
      stats: { courses: Object.keys(doc.courses).length, sections: secs, events: doc.events.length },
      unparsed: parsed.unparsed, conflicts: parsed.conflicts, report,
    });
  } catch (e) {
    return JSON.stringify({ ok: false, error: String((e && e.message) || e) });
  }
}
