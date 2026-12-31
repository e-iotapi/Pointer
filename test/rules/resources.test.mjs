// firestore.rules for resources, their version marker, reports and flags
// (docs/topics/03_roles_and_rules.md).
import { createHash } from 'node:crypto';
import { describe, test } from 'node:test';
import { assertFails, assertSucceeds } from '@firebase/rules-unit-testing';
import { collection, deleteDoc, doc, getDoc, getDocs, query, serverTimestamp, setDoc, where, writeBatch } from 'firebase/firestore';
import { ADMIN, OTHER, OWNER, PRES, STUDENT, as, bump as mark, days, name, seed, useEmulator } from './helpers.mjs';

useEmulator();

const CR = 'f20240010@goa.bits-pilani.ac.in';
const hash = (uid, rid) => createHash('sha256').update(uid + rid).digest('hex');

async function withCr() {
  await seed(async (db) => {
    await setDoc(doc(db, 'grants', `course|goa|EEE F211|${CR}`), {
      role: 'course', campus: 'goa', scope: 'EEE F211', email: CR, name: name(CR), active: true, expiresAt: days(100),
    });
    await setDoc(doc(db, 'staff', CR), {
      email: CR, campus: 'goa', admin: false, presidentOf: [], courses: ['EEE F211'], owner: false, expiresAt: days(100),
    });
  });
}

function base(extra = {}) {
  return {
    title: 'Tutorial sheets',
    url: 'https://drive.google.com/drive/folders/abc',
    host: 'drive.google.com',
    kind: 'folder',
    campus: 'goa',
    department: 'ELEC',
    scope: 'department',
    courseIds: [],
    pinnedToDepartment: false,
    removed: false,
    actingFor: '',
    ...extra,
  };
}

/// A resource write the way the app makes it: resource, audit, version bump.
async function put(db, actor, id, data, { update = false, bump = true, auditPath, link, campus = data.campus ?? 'goa' } = {}) {
  const b = writeBatch(db);
  const a = doc(collection(db, 'audit'));
  const ref = doc(db, 'resources', id);
  if (update) {
    b.update(ref, { ...data, auditId: a.id });
  } else {
    b.set(ref, {
      ...data,
      addedBy: { email: actor, name: name(actor) },
      addedAt: serverTimestamp(),
      auditId: a.id,
    });
  }
  b.set(a, {
    actor: { email: actor, name: name(actor), role: 'test' },
    action: 'resource', path: auditPath ?? `resources/${id}`, campus, at: serverTimestamp(),
  });
  mark(b, db, campus, 'resources');
  if (bump) {
    const v = (await getDoc(doc(db, 'resourceVersions', campus))).data()?.v ?? 0;
    const copy = link ?? (update ? null : (({ title, url, department, scope, courseIds, pinnedToDepartment }) =>
      ({ title, url, department, scope, courseIds, pinnedToDepartment }))(data));
    b.set(doc(db, 'resourceVersions', campus),
      copy ? { v: v + 1, k: id, links: { [id]: copy } } : { v: v + 1 }, { merge: true });
  }
  return b.commit();
}

async function existing(id, data) {
  await seed(async (db) => {
    await setDoc(doc(db, 'resources', id), {
      ...base(data), addedBy: { email: PRES, name: name(PRES) }, addedAt: new Date(), auditId: 'x',
    });
    await setDoc(doc(db, 'resourceVersions', 'goa'), { v: 5 });
  });
}

function report(db, uid, rid, count, reason = 'broken') {
  const b = writeBatch(db);
  b.set(doc(db, 'resourceReports', rid, 'entries', hash(uid, rid)), {
    reason, campus: 'goa', createdAt: serverTimestamp(),
  });
  b.set(doc(db, 'resourceFlags', rid), {
    campus: 'goa', department: 'ELEC', courseIds: [], open: true, count, reasons: { [reason]: count }, lastAt: serverTimestamp(),
  });
  return b.commit();
}

describe('resources', () => {
  test('a president adds to their department; any http(s) website', async () => {
    await assertSucceeds(put(as(PRES), PRES, 'r1', base()));
    await assertSucceeds(put(as(PRES), PRES, 'r2', base({ url: 'https://en.wikipedia.org/wiki/X' })));
    await assertSucceeds(put(as(PRES), PRES, 'r3', base({ url: 'http://example.edu/notes.pdf' })));
    await assertFails(put(as(PRES), PRES, 'r6', base({ url: 'javascript:alert(1)' })));
    await assertFails(put(as(PRES), PRES, 'r7', base({ url: 'https://localhost/x' })));
    await assertFails(put(as(PRES), PRES, 'r8', base({ url: 'ftp://files.example.com/x' })));
    await assertFails(put(as(PRES), PRES, 'r4', base({ department: 'CS' })));
    await assertFails(put(as(STUDENT), STUDENT, 'r5', base()));
  });

  test('every write moves the campus version and is audited', async () => {
    await assertFails(put(as(PRES), PRES, 'r1', base(), { bump: false }));
    await assertFails(put(as(PRES), PRES, 'r1', base(), { auditPath: 'resources/other' }));
  });

  test('the campus copy of a link matches the link', async () => {
    const b = base();
    await assertFails(put(as(PRES), PRES, 'r1', b, { link: { ...b, url: 'https://evil.example.com/' } }));
    await assertSucceeds(put(as(PRES), PRES, 'r1', b));
    const v = await getDoc(doc(as(STUDENT), 'resourceVersions', 'goa'));
    if (v.data().links.r1.url !== b.url) throw new Error('no copy');
  });

  test('a new link has the app\'s fields with the right types, and no others', async () => {
    const long = (n) => 'x'.repeat(n);
    const bad = [
      { extra: 1 }, { notes: long(900000) }, { host: 5 }, { host: long(501) }, { kind: 'page' }, { kind: 5 },
      { courseIds: [{ a: 1 }] }, { courseIds: [long(500)] }, { courseIds: [5] }, { courseIds: [true] }, { courseIds: ['notes'] }, { courseIds: [''] }, { courseIds: ['CS F111', ''] }, { courseIds: ['', 'CS F111'] }, { order: 'first' }, { order: 1.5 },
      { batchId: 5 }, { actingFor: { a: 1 } }, { rejectedReason: long(201) },
    ];
    for (const [i, extra] of bad.entries()) {
      await assertFails(put(as(PRES), PRES, `b${i}`, base(extra))).catch((e) => { throw new Error(`${JSON.stringify(extra).slice(0, 60)}: ${e.message}`); });
    }
    for (const [i, kind] of ['video', 'doc', 'folder', 'link'].entries()) await assertSucceeds(put(as(PRES), PRES, `k${i}`, base({ kind })));
  });

  test('the campus copy takes the app\'s fields, short and typed', async () => {
    const d = base();
    const { title, url, department, scope, courseIds, pinnedToDepartment } = d;
    const copy = { title, url, department, scope, courseIds, pinnedToDepartment };
    const long = 'x'.repeat(100000);
    const bad = [
      { extra: 1 }, { host: 5 }, { host: 'elsewhere.com' }, { host: long }, { kind: { a: 1 } }, { addedAt: 'today' }, { addedAt: { a: long } },
      { addedBy: 'me' }, { addedBy: { name: 5 } }, { addedBy: { name: long } }, { addedBy: { name: 'P', phone: '1' } }, { order: 3 },
    ];
    for (const extra of bad) await assertFails(put(as(PRES), PRES, 'r1', d, { link: { ...copy, ...extra } }));
    const k = { ...copy, host: d.host, kind: d.kind };
    for (const top of [{ k: long }, { k: 5 }]) {
      await existing('r9', {});
      await assertFails(setDoc(doc(as(STUDENT), 'resourceVersions', 'goa'), { v: 6, ...top }, { merge: true }));
    }
    await seed((db) => deleteDoc(doc(db, 'resourceVersions', 'goa')));
    // What ResourceStore._bump writes.
    await assertSucceeds(put(as(PRES), PRES, 'r1', d, { link: {
      ...k, addedBy: { name: name(PRES), email: PRES }, addedAt: Date.now(),
    } }));
  });

  // tools/import planRebuild copies a contributor's link with its batch and reason fields.
  test('a copy the import rebuilt can still be edited', async () => {
    const d = base({ batchId: 'b1' });
    const added = { addedBy: { name: name(PRES), email: PRES } };
    await seed(async (db) => {
      await setDoc(doc(db, 'resources', 'i1'), { ...d, ...added, addedAt: new Date(), auditId: 'x' });
      const { campus, removed, actingFor, ...copy } = d;
      await setDoc(doc(db, 'resourceVersions', 'goa'), { v: 1, k: 'rebuild', links: { i1: { ...copy, ...added, addedAt: 5 } } });
    });
    await assertSucceeds(put(as(PRES), PRES, 'i1', { title: 'Renamed' }, { update: true, link: { title: 'Renamed' } }));
  });

  test('a link may carry a whole-number order, the same on its copy', async () => {
    const d = base({ order: 3 });
    const { title, url, department, scope, courseIds, pinnedToDepartment } = d;
    const copy = { title, url, department, scope, courseIds, pinnedToDepartment };
    await assertFails(put(as(PRES), PRES, 'r1', d, { link: { ...copy, order: 4 } }));
    await assertFails(put(as(PRES), PRES, 'r1', d, { link: copy }));
    await assertSucceeds(put(as(PRES), PRES, 'r1', d, { link: { ...copy, order: 3 } }));
    await assertFails(put(as(PRES), PRES, 'r1', { order: 'x' }, { update: true }));
  });

  test('a link stored before host and kind were checked can still be edited', async () => {
    await seed(async (db) => {
      const { host, kind, ...old } = base();
      await setDoc(doc(db, 'resources', 'o1'), { ...old, addedBy: { email: PRES, name: name(PRES) }, addedAt: new Date(), auditId: 'x' });
      await setDoc(doc(db, 'resourceVersions', 'goa'), { v: 5 });
    });
    await assertSucceeds(put(as(PRES), PRES, 'o1', { title: 'Renamed' }, { update: true }));
    await assertFails(put(as(PRES), PRES, 'o1', { host: 5 }, { update: true }));
    await assertSucceeds(put(as(PRES), PRES, 'o1', { host: null }, { update: true })); // none
    await assertFails(put(as(PRES), PRES, 'o1', { courseIds: [{ a: 1 }] }, { update: true }));
  });

  test('an edit changes the app\'s fields only, staff and owners included', async () => {
    await existing('d1', {});
    for (const extra of [{ notes: 1 }, { campus: 'pilani' }, { department: 'CS' }, { scope: 'course' }, { addedBy: { email: PRES, name: 'X' } }, { addedAt: 5 }, { batchId: 'b' }]) {
      await assertFails(put(as(PRES), PRES, 'd1', { title: 'T2', ...extra }, { update: true, campus: 'goa' }));
      await assertFails(put(as(OWNER), OWNER, 'd1', { title: 'T2', ...extra }, { update: true, campus: 'goa' }));
    }
    // ResourceStore.update, whole.
    await assertSucceeds(put(as(PRES), PRES, 'd1', {
      title: 'T2', url: 'https://youtu.be/x', host: 'youtu.be', kind: 'video', courseIds: ['BITS F10l', 'EEE F211'],
      pinnedToDepartment: true, removed: false, actingFor: '',
    }, { update: true }));
  });

  test('a CR adds course links for their own course only', async () => {
    await withCr();
    const course = { scope: 'course', courseIds: ['EEE F211'], actingFor: 'EEE F211', pinnedToDepartment: true };
    await assertSucceeds(put(as(CR), CR, 'c1', base(course)));
    await assertFails(put(as(CR), CR, 'c2', base({ ...course, courseIds: ['EEE F212'], actingFor: 'EEE F212' })));
    await assertFails(put(as(CR), CR, 'c3', base()));
  });

  test('a CR picks a department link without editing it', async () => {
    await withCr();
    await existing('d1', {});
    await assertSucceeds(put(as(CR), CR, 'd1', { courseIds: ['EEE F211'], actingFor: 'EEE F211' }, { update: true }));
    await assertFails(put(as(CR), CR, 'd1', { title: 'Mine now', actingFor: 'EEE F211' }, { update: true }));
  });

  test('an admin adds and edits links on their own campus only', async () => {
    const pilani = base({ campus: 'pilani' });
    await assertSucceeds(put(as(ADMIN), ADMIN, 'a1', pilani));
    await assertSucceeds(put(as(ADMIN), ADMIN, 'a1', { title: 'Renamed' }, { update: true, campus: 'pilani' }));
    await assertFails(put(as(ADMIN), ADMIN, 'a2', base()));
    await existing('d1', {});
    await assertFails(put(as(ADMIN), ADMIN, 'd1', { title: 'Renamed' }, { update: true }));
  });

  test('read on the same campus only', async () => {
    await existing('d1', {});
    await assertSucceeds(getDocs(query(collection(as(STUDENT), 'resources'), where('campus', '==', 'goa'), where('department', '==', 'ELEC'))));
    await assertFails(getDoc(doc(as(OTHER), 'resources', 'd1')));
  });
});

describe('reports', () => {
  test('one report per person, pseudonymous, counted by one', async () => {
    await existing('d1', {});
    await assertSucceeds(report(as(STUDENT), STUDENT, 'd1', 1));
    await assertFails(report(as(STUDENT), STUDENT, 'd1', 2));
    await assertFails(report(as(CR), CR, 'd1', 5));
    await assertSucceeds(report(as(CR), CR, 'd1', 2));
    await assertFails(report(as(OTHER), OTHER, 'd1', 3));
  });

  // A report with parts of its flag and entry replaced.
  const odd = (flag = {}, entry = {}, rid = 'd1') => {
    const db = as(STUDENT);
    const b = writeBatch(db);
    b.set(doc(db, 'resourceReports', rid, 'entries', hash(STUDENT, rid)), {
      reason: 'broken', campus: 'goa', createdAt: serverTimestamp(), ...entry,
    });
    b.set(doc(db, 'resourceFlags', rid), {
      campus: 'goa', department: 'ELEC', courseIds: [], open: true, count: 1, reasons: { broken: 1 }, lastAt: serverTimestamp(), ...flag,
    });
    return b.commit();
  };

  test('the counts by reason and the course list are plain and short', async () => {
    await existing('d1', {});
    const long = 'x'.repeat(100000);
    const bad = [
      { reasons: { broken: 'one' } }, { reasons: { broken: 1.5 } }, { reasons: { rude: 1 } }, { reasons: [1] }, { reasons: 'broken' },
      { reasons: { broken: 1, [long.slice(0, 1000)]: 1 } }, { reasons: null }, { courseIds: 'EEE F211' }, { courseIds: [{ a: 1 }] }, { courseIds: [long] }, { courseIds: [5] }, { courseIds: ['x'] },
      { courseIds: Array(21).fill('CS F111') }, { count: '1' }, { auditId: { a: 1 } }, { extra: 1 },
    ];
    for (const flag of bad) await assertFails(odd(flag));
    for (const entry of [{ note: 5 }, { note: { a: 1 } }, { note: 'x'.repeat(301) }, { reason: 'rude' }, { extra: 1 }]) await assertFails(odd({}, entry));
    await assertSucceeds(odd({ reasons: { broken: 1, wrong: 0, spam: 0, other: 0 } }, { note: 'It is gone' }));
  });

  test('the link exists and names its campus and department; its course list may have moved on', async () => {
    await existing('d1', { courseIds: ['EEE F211', 'EEE F212'] });
    await assertFails(odd({}, {}, 'nothing'));
    await assertFails(odd({ department: 'CS' }));
    await assertFails(odd({ campus: 'hyderabad' }));
    await assertSucceeds(odd({ courseIds: ['EEE F211'] })); // the reporter's saved copy, a little old
  });

  test('the fixers list and dismiss; students do not', async () => {
    await existing('d1', {});
    await report(as(STUDENT), STUDENT, 'd1', 1);
    const open = (db) => getDocs(query(collection(db, 'resourceFlags'),
      where('campus', '==', 'goa'), where('department', '==', 'ELEC'), where('open', '==', true)));
    await assertSucceeds(open(as(PRES)));
    await assertFails(open(as(STUDENT)));

    const dismiss = (db, actor) => {
      const b = writeBatch(db);
      const a = doc(collection(db, 'audit'));
      b.update(doc(db, 'resourceFlags', 'd1'), { open: false, auditId: a.id });
      b.set(a, { actor: { email: actor, name: name(actor), role: 'test' }, action: 'dismiss', path: 'resourceFlags/d1', campus: 'goa', at: serverTimestamp() });
      return b.commit();
    };
    await assertFails(dismiss(as(STUDENT), STUDENT));
    await assertSucceeds(dismiss(as(PRES), PRES));
  });

  // W0: readsFlags reads the staff index before isOwner(); an owner has no staff doc.
  test('an owner with no staff doc lists and reads flags on any campus', async () => {
    await existing('d1', {});
    await report(as(STUDENT), STUDENT, 'd1', 1);
    const open = (db) => getDocs(query(collection(db, 'resourceFlags'),
      where('campus', '==', 'goa'), where('department', '==', 'ELEC'), where('open', '==', true)));
    await assertSucceeds(open(as(OWNER)));
    await assertSucceeds(getDoc(doc(as(OWNER), 'resourceFlags', 'd1')));
  });
});
