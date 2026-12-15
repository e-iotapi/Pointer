// The Timetable page's check panel, as pure code so Node tests cover it (also copied to web/tt/).
const secKey = (id, s) => `${id}|${s.ty}${s.no}`;
const sections = (doc) => {
  const m = new Map();
  for (const [id, c] of Object.entries(doc?.courses ?? {})) for (const s of c.sec ?? []) m.set(secKey(id, s), s);
  return m;
};
const hm = (m) => `${Math.floor(m / 60)}:${String(m % 60).padStart(2, '0')}`;
const DAYS = ['', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'];

/** New sections keep the profIds of the live section with the same key and the same prof names. */
export function carryProfIds(doc, live) {
  const old = sections(live);
  for (const [id, c] of Object.entries(doc.courses)) {
    for (const s of c.sec) {
      const o = old.get(secKey(id, s));
      if (o?.profIds && JSON.stringify(o.prof) === JSON.stringify(s.prof)) s.profIds = [...o.profIds];
    }
  }
  return doc;
}

const shown = (xs, n = 20) => (xs.length > n ? [...xs.slice(0, n), `... and ${xs.length - n} more`] : xs);

export function checkTimetable({ doc, live = null, liveSem = null, catalogIds = new Set(), campus, sem, pdf = {}, unparsed = [], conflicts = [] }) {
  const checks = [];
  // items: the sections ('CS F111|L1') a warning is about, so the page can open each for a fix.
  const add = (level, id, title, detail = [], items = []) => checks.push({ level, id, title, detail, items });
  const now = sections(doc);
  const ids = Object.keys(doc.courses);

  if (!ids.length) add('error', 'empty', 'No courses were found in this PDF');
  if (pdf.campus && pdf.campus !== campus) add('error', 'campus', `This PDF is for ${pdf.campus}, not ${campus}`);
  if (pdf.sem && pdf.sem !== sem) add('error', 'sem', `This PDF says ${pdf.sem}, but ${sem} is selected`);
  if (liveSem && sem < liveSem) add('error', 'older', `${sem} is older than the live semester ${liveSem}; students would go backwards`);
  if (unparsed.length) add('fix', 'unparsed', `${unparsed.length} rows could not be read: fix or skip each one`, shown(unparsed.map((u) => `page ${u.page} line ${u.line}: ${u.why}`)));
  if (conflicts.length) add('warn', 'conflicts', `${conflicts.length} exam times differ between sections of one course (first kept)`, shown(conflicts.map((c) => `${c.id} ${c.field}`)), [...now.keys()].filter((k) => conflicts.some((c) => k.startsWith(`${c.id}|`))));
  const missing = ids.filter((id) => !catalogIds.has(id));
  if (missing.length) add('warn', 'catalogue', `${missing.length} courses are not in the catalogue yet (the owner script adds them)`, shown(missing));
  const liveN = sections(live).size;
  if (liveN && now.size < liveN * 0.7) add('warn', 'fewer', `${now.size} sections against ${liveN} live`);

  // Same room, overlapping slot, different sections.
  const clash = [];
  const clashKeys = new Set();
  const byRoom = new Map();
  for (const [k, s] of now) {
    if (!s.room) continue;
    for (const sl of s.slots) (byRoom.get(s.room) ?? byRoom.set(s.room, []).get(s.room)).push({ k, ...sl });
  }
  for (const [room, xs] of byRoom) {
    for (let i = 0; i < xs.length; i++) for (let j = i + 1; j < xs.length; j++) {
      const a = xs[i], b = xs[j];
      if (a.k !== b.k && a.d === b.d && a.s < b.e && b.s < a.e) clashKeys.add(a.k).add(b.k), clash.push(`${room} ${DAYS[a.d]} ${hm(Math.max(a.s, b.s))}: ${a.k} and ${b.k}`);
    }
  }
  if (clash.length) add('warn', 'clash', `${clash.length} room clashes`, shown(clash), [...clashKeys].sort());

  const norooms = [...now].filter(([, s]) => !s.room).map(([k]) => k);
  const notimes = [...now].filter(([, s]) => !s.slots.length).map(([k]) => k);
  if (norooms.length) add('warn', 'norooms', `${norooms.length} sections have no room (allowed)`, [], norooms);
  if (notimes.length) add('warn', 'notimes', `${notimes.length} sections have no time`, shown(notimes), notimes);

  const odd = [], oddKeys = new Set();
  for (const [k, s] of now) for (const sl of s.slots) if (sl.s < 360 || sl.e > 1320) oddKeys.add(k), odd.push(`${k} ${DAYS[sl.d]} ${hm(sl.s)}-${hm(sl.e)}`);
  if (odd.length) add('warn', 'times', `${odd.length} slots fall outside 6:00 to 22:00`, shown(odd), [...oddKeys]);
  else add('ok', 'times', 'Every slot is between 6:00 and 22:00');

  const old = sections(live);
  const diff = { added: 0, removed: 0, changed: 0 };
  for (const [k, s] of now) {
    if (!old.has(k)) diff.added++;
    else if (JSON.stringify(old.get(k)) !== JSON.stringify(s)) diff.changed++;
  }
  for (const k of old.keys()) if (!now.has(k)) diff.removed++;
  // 'fix' rows: raw text and place, for the admin to enter by hand. Screen only, never stored.
  const fix = unparsed.map((u) => ({ page: u.page, line: u.line, text: u.text ?? '', why: u.why }));
  return { checks, fix, diff, canPublish: !checks.some((c) => c.level === 'error') };
}
