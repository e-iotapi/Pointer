// firestore.rules: every shared write moves its path's marker on the campus
// head by exactly one, in the same batch (docs/topics/04_quota_and_perf.md).
// Each collection: the write with its bump succeeds, without it fails.
import { createHash } from 'node:crypto';
import { describe, test } from 'node:test';
import { assertFails, assertSucceeds } from '@firebase/rules-unit-testing';
import { collection, doc, getDoc, increment, serverTimestamp, setDoc, updateDoc, writeBatch } from 'firebase/firestore';
import {
  ADMIN, ADMIN_GOA, adminGoa, OTHER, OWNER, PRES, STUDENT,
  appoint, as, bump, days, name, seed, useEmulator,
} from './helpers.mjs';

useEmulator();

const C = 'EEE F211';
const hash = (uid, key) => createHash('sha256').update(uid + key).digest('hex');
const auditEntry = (db, actor, path, campus = 'goa') => {
  const a = doc(collection(db, 'audit'));
  return [a, {
    actor: { email: actor, name: name(actor), role: 'test' }, action: 'x', path, campus, at: serverTimestamp(),
  }];
};

describe('the head rule', () => {
  const heads = (db, campus, v) => setDoc(doc(db, 'heads', campus), { v }, { merge: true });
  const inc = (...paths) => Object.fromEntries(paths.map((p) => [p, increment(1)]));

  test('a student moves markers on their own campus, up to four at once', async () => {
    await assertSucceeds(heads(as(STUDENT), 'goa', inc('a', 'b', 'c', 'd')));
    await assertFails(heads(as(STUDENT), 'goa', inc('e', 'f', 'g', 'h', 'i')));
    await assertFails(heads(as(STUDENT), 'hyderabad', inc('a')));
    await assertSucceeds(heads(as(OTHER), 'hyderabad', inc('a')));
  });

  test('only the v map, and only as a map', async () => {
    await assertFails(setDoc(doc(as(STUDENT), 'heads', 'goa'), { v: 3 }, { merge: true }));
    await assertFails(setDoc(doc(as(STUDENT), 'heads', 'goa'),
      { v: inc('a'), catalog: 9 }, { merge: true }));
    await assertFails(setDoc(doc(as(STUDENT), 'heads', 'goa'),
      { v: inc('a'), offerings: { x: increment(1) } }, { merge: true }));
  });

  test('a marker key cannot be removed', async () => {
    await seed(async (db) => { await setDoc(doc(db, 'heads', 'goa'), { v: { a: 2, b: 1 } }); });
    await assertFails(setDoc(doc(as(STUDENT), 'heads', 'goa'), { v: { a: 2 } }));
    await assertSucceeds(heads(as(STUDENT), 'goa', inc('a')));
  });

  test('the marker map stays small', async () => {
    const st = as(STUDENT);
    await assertFails(heads(st, 'goa', Object.fromEntries(
      Array.from({ length: 3001 }, (_, i) => [`k${i}`, increment(1)]))));
  });

  test('owners and admins reach any campus', async () => {
    await assertSucceeds(heads(as(OWNER), 'hyderabad', inc('a')));
    await assertSucceeds(heads(as(ADMIN), 'pilani', inc('a')));
  });
});

// lib/core/heads/paths.dart; parity.test.mjs checks the rules hold the same list.
const FIXED = ['resources', 'reps', 'reviews', 'grants', 'owners', 'terms', 'staff', 'reviewGate',
  'timetable', 'leaderboard', 'courseClaims', 'roles', 'notices'];

describe('the fixed marker paths hold whole numbers, one step at a time', () => {
  const set = (db, v) => setDoc(doc(db, 'heads', 'goa'), { v }, { merge: true });
  const stored = (v) => seed((db) => setDoc(doc(db, 'heads', 'goa'), { v }));

  for (const k of FIXED) test(k, async () => {
    const st = as(STUDENT);
    await assertFails(set(st, { [k]: 5 })); // a first value is 1
    await assertSucceeds(set(st, { [k]: increment(1) }));
    await assertSucceeds(set(st, { [k]: increment(1) }));
    await assertFails(set(st, { [k]: increment(2) }));
    await assertFails(set(st, { [k]: increment(-1) }));
    await assertFails(set(st, { [k]: increment(0.5) }));
    for (const bad of ['3', 'x', 2.5, -1, null, true, {}, [], Number.NaN, Number.POSITIVE_INFINITY]) {
      await assertFails(set(st, { [k]: bad }));
    }
  });

  test('an upper bound, and no step from a negative number', async () => {
    await stored({ resources: 1e9 - 1, staff: -4 });
    await assertSucceeds(set(as(STUDENT), { resources: increment(1) }));
    await assertFails(set(as(STUDENT), { resources: increment(1) }));
    await assertFails(set(as(STUDENT), { staff: increment(1) }));
  });

  for (const bad of [3.5, 'x', null]) test(`a stored ${bad} waits for the console, an owner included; the other markers still move`, async () => {
    await stored({ resources: bad, staff: 2 });
    for (const who of [STUDENT, OWNER]) {
      await assertFails(set(as(who), { resources: increment(1) }));
      await assertFails(set(as(who), { resources: 4 }));
      await assertFails(set(as(who), { resources: 1 }));
    }
    await assertSucceeds(set(as(STUDENT), { staff: increment(1) }));
  });

  test('a per-course or per-department marker takes whole numbers too', async () => {
    await stored({ [`reviews/${C}`]: 3 });
    for (const key of [`reviews/${C}`, 'reviews/CS F111', 'pending/ELEC', 'anything']) {
      for (const bad of ['x', 2.5, -1, null, true, [1], { a: 1 }, 1e11]) await assertFails(set(as(STUDENT), { [key]: bad }));
    }
    await assertSucceeds(set(as(STUDENT), { [`reviews/${C}`]: increment(1), 'reviews/CS F111': increment(1) }));
    for (const text of ['', '3', '4']) await assertFails(set(as(STUDENT), { 'reviews/CS F211': text }));
  });

  test('no marker jumps, so none can be put where the next step is refused', async () => {
    await stored({ [`reviews/${C}`]: 3, 'reviews/CS F111': 7 });
    for (const key of [`reviews/${C}`, 'reviews/CS F999']) {
      for (const far of [9, 9999999999, Number.MAX_SAFE_INTEGER]) await assertFails(set(as(STUDENT), { [key]: far }));
      await assertFails(set(as(STUDENT), { [key]: increment(1000) }));
    }
    // Four at once, each its own step; one bad one among them is enough to refuse.
    const four = { [`reviews/${C}`]: increment(1), 'reviews/CS F111': increment(1), 'pending/ELEC': increment(1), 'professors/ELEC': increment(1) };
    await assertFails(set(as(STUDENT), { ...four, 'professors/ELEC': 50 }));
    await assertSucceeds(set(as(STUDENT), four));
  });

  test('a marker already at a large number keeps moving', async () => {
    await stored({ [`reviews/${C}`]: 9999999999, 'reviews/CS F111': 7 });
    await assertSucceeds(set(as(STUDENT), { [`reviews/${C}`]: increment(1) }));
    await assertSucceeds(set(as(STUDENT), { [`reviews/${C}`]: increment(1), 'reviews/CS F111': increment(1) }));
  });

  test('a fixed path beside open ones: each is still held to one step', async () => {
    await stored({ reviews: 7, [`reviews/${C}`]: 3 });
    await assertSucceeds(set(as(STUDENT), { reviews: increment(1), [`reviews/${C}`]: increment(1), 'professors/ELEC': increment(1) }));
    await assertFails(set(as(STUDENT), { reviews: increment(3), [`reviews/${C}`]: increment(1) }));
  });
});

describe('a marker moves by exactly one, on the right path', () => {
  const link = {
    title: 'T', url: 'https://example.com/a', host: 'example.com', kind: 'folder', campus: 'goa',
    department: 'ELEC', scope: 'department', courseIds: [], pinnedToDepartment: false, removed: false, actingFor: '',
  };

  // This test used to start from a stored 'x' and 3.5 and see the next bump heal
  // them. Neither heals now, repairs included (owner, 2026-12-31): a marker is a
  // whole number one above the last and no other value can be written, so one that
  // is there is corrected in the console. See 'waits for the console' below.
  test('resources', async () => {
    const put = async (by, path = 'resources') => {
      const db = as(PRES);
      const b = writeBatch(db);
      const [a, ad] = auditEntry(db, PRES, 'resources/r1');
      b.set(doc(db, 'resources', 'r1'), { ...link, addedBy: { email: PRES, name: name(PRES) }, addedAt: serverTimestamp(), auditId: a.id });
      b.set(a, ad);
      b.set(doc(db, 'resourceVersions', 'goa'), { v: 1, k: 'r1', links: { r1: {
        title: link.title, url: link.url, department: 'ELEC', scope: 'department', courseIds: [], pinnedToDepartment: false,
      } } });
      if (by) bump(b, db, 'goa', path, by);
      return b.commit();
    };
    await assertFails(put(0));
    await assertFails(put(2));
    await assertFails(put(1, 'reps'));
    await assertSucceeds(put(1));
    // An update, too.
    const upd = (marker) => {
      const db = as(PRES);
      const b = writeBatch(db);
      const [a, ad] = auditEntry(db, PRES, 'resources/r1');
      b.update(doc(db, 'resources', 'r1'), { title: 'T2', auditId: a.id });
      b.set(a, ad);
      b.set(doc(db, 'resourceVersions', 'goa'), { v: 2 }, { merge: true });
      if (marker) bump(b, db, 'goa', 'resources');
      return b.commit();
    };
    await assertFails(upd(false));
    await assertSucceeds(upd(true));
  });

  test('professors, by department', async () => {
    await adminGoa();
    const add = (id, dept, marker) => {
      const db = as(ADMIN_GOA);
      const b = writeBatch(db);
      const [a, ad] = auditEntry(db, ADMIN_GOA, `professors/${id}`);
      b.set(a, ad);
      b.set(doc(db, 'professors', id), {
        name: 'Dr. R. Menon', campus: 'goa', department: dept, aliases: [], nameTokens: [], mergedIds: [], active: true,
        updatedBy: { email: ADMIN_GOA, name: name(ADMIN_GOA) }, updatedAt: serverTimestamp(), auditId: a.id,
      });
      if (marker) bump(b, db, 'goa', marker);
      return b.commit();
    };
    await assertFails(add('p1', 'ELEC', null));
    await assertFails(add('p1', 'ELEC', 'professors/CS'));
    await assertSucceeds(add('p1', 'ELEC', 'professors/ELEC'));
    // An edit.
    const edit = (marker) => {
      const db = as(PRES);
      const b = writeBatch(db);
      const [a, ad] = auditEntry(db, PRES, 'professors/p1');
      b.set(a, ad);
      b.update(doc(db, 'professors', 'p1'), {
        name: 'Ramesh Menon', updatedBy: { email: PRES, name: name(PRES) }, updatedAt: serverTimestamp(), auditId: a.id,
      });
      if (marker) bump(b, db, 'goa', 'professors/ELEC');
      return b.commit();
    };
    await assertFails(edit(false));
    await assertSucceeds(edit(true));
  });

  test('grants (admin grants count on the goa head)', async () => {
    const cr = { role: 'course', campus: 'goa', scope: C, email: STUDENT };
    await assertFails(appoint(as(PRES), PRES, cr, { courses: [C] }, { marker: false }));
    await assertSucceeds(appoint(as(PRES), PRES, cr, { courses: [C] }));
    const admin = { role: 'admin', campus: 'all', scope: 'all', email: STUDENT };
    await assertFails(appoint(as(OWNER), OWNER, admin, { admin: true }, { marker: false }));
    await assertSucceeds(appoint(as(OWNER), OWNER, admin, { admin: true }));
  });

  test('volunteers, by department', async () => {
    const offer = { name: name(STUDENT), email: STUDENT, campus: 'goa', courseId: C, dept: 'ELEC', term: '2026-27-1', open: true, createdAt: serverTimestamp() };
    const id = `goa|${C}|${STUDENT}`;
    const make = (path) => {
      const db = as(STUDENT);
      const b = writeBatch(db);
      b.set(doc(db, 'volunteers', id), offer);
      if (path) bump(b, db, 'goa', path);
      return b.commit();
    };
    await assertFails(make(null));
    await assertFails(make('volunteers/CS'));
    await assertSucceeds(make('volunteers/ELEC'));
    const close = (who, campus, path) => {
      const db = as(who);
      const b = writeBatch(db);
      b.update(doc(db, 'volunteers', id), { open: false });
      if (path) bump(b, db, campus, path);
      return b.commit();
    };
    await assertFails(close(STUDENT, 'goa', null));
    await assertSucceeds(close(STUDENT, 'goa', 'volunteers/ELEC'));
    await seed((db) => updateDoc(doc(db, 'volunteers', id), { open: true }));
    const dismiss = (marker) => {
      const db = as(PRES);
      const b = writeBatch(db);
      b.update(doc(db, 'volunteers', id), { open: false, closedBy: { email: PRES, name: 'P' } });
      if (marker) bump(b, db, 'goa', 'volunteers/ELEC');
      return b.commit();
    };
    await assertFails(dismiss(false));
    await assertSucceeds(dismiss(true));
  });

  test('staffContacts and the directory share the staff marker', async () => {
    const save = (who, marker) => {
      const db = as(who);
      const b = writeBatch(db);
      b.set(doc(db, 'staffContacts', who), { name: 'P', phone: '+91 98765 43210', email: who, updatedAt: serverTimestamp() });
      if (marker) bump(b, db, 'goa', 'staff');
      return b.commit();
    };
    await assertFails(save(PRES, false));
    await assertSucceeds(save(PRES, true));
    // An owner has no campus of their own: the goa head carries it.
    await assertFails(save(OWNER, false));
    await assertSucceeds(save(OWNER, true));

    const until = days(100);
    await seed((db) => updateDoc(doc(db, 'grants', `dept|goa|ELEC|${PRES}`), { expiresAt: until }));
    const e = {
      name: 'P', campus: 'goa', updatedAt: serverTimestamp(), email: PRES,
      roles: [{ role: 'dept', scope: 'ELEC', programme: 'A3', until }],
    };
    const dir = (marker) => {
      const db = as(PRES);
      const b = writeBatch(db);
      b.set(doc(db, 'directory', PRES), e);
      if (marker) bump(b, db, 'goa', 'staff');
      return b.commit();
    };
    await assertFails(dir(false));
    await assertSucceeds(dir(true));
  });

  test('repIndex moves reps, beside the directory entry moving staff', async () => {
    const until = days(100);
    await seed((db) => updateDoc(doc(db, 'grants', `dept|goa|ELEC|${PRES}`), { expiresAt: until }));
    const e = {
      name: 'P', campus: 'goa', updatedAt: serverTimestamp(), email: PRES,
      roles: [{ role: 'dept', scope: 'ELEC', programme: 'A3', until }],
    };
    const save = (paths, together = false) => {
      const db = as(PRES);
      const b = writeBatch(db);
      b.set(doc(db, 'directory', PRES), e);
      b.set(doc(db, 'repIndex', 'goa'), { k: PRES, p: { [PRES]: e } }, { merge: true });
      if (together) {
        b.set(doc(db, 'heads', 'goa'), { v: Object.fromEntries(paths.map((p) => [p, increment(1)])) }, { merge: true });
      } else {
        for (const p of paths) bump(b, db, 'goa', p);
      }
      return b.commit();
    };
    await assertFails(save(['staff']));
    await assertFails(save(['reps']));
    await assertSucceeds(save(['staff', 'reps'], true));
  });

  // What the app's bumpPath does: one set per path, same head, same batch.
  test('two bumps on one head in one batch count together', async () => {
    const until = days(100);
    await seed((db) => updateDoc(doc(db, 'grants', `dept|goa|ELEC|${PRES}`), { expiresAt: until }));
    const e = {
      name: 'P', campus: 'goa', updatedAt: serverTimestamp(), email: PRES,
      roles: [{ role: 'dept', scope: 'ELEC', programme: 'A3', until }],
    };
    const db = as(PRES);
    const b = writeBatch(db);
    b.set(doc(db, 'directory', PRES), e);
    b.set(doc(db, 'repIndex', 'goa'), { k: PRES, p: { [PRES]: e } }, { merge: true });
    bump(b, db, 'goa', 'staff');
    bump(b, db, 'goa', 'reps');
    await assertSucceeds(b.commit());
  });

  for (const text of [null, '3', 'x']) test(`reviewIndex moves reviews; the campus copy moves reviews/<course>${text ? `; text on a per-course marker (${text}) is put right by the next review` : ''}`, async () => {
    if (text) await seed((db) => setDoc(doc(db, 'heads', 'goa'), { v: { reviews: 4, [`reviews/${C}`]: text } }));
    await seed((db) => setDoc(doc(db, 'professors', 'p1'), { name: 'p1', campus: 'goa', department: 'ELEC' }));
    const id = hash(STUDENT, C);
    const post = (paths) => {
      const db = as(STUDENT);
      const b = writeBatch(db);
      const d = {
        courseId: C, department: 'ELEC', stars: 4, recommend: true, text: 'Good', campus: 'goa', term: '2025-26-2',
        professorId: 'p1', hidden: false, helpful: 0, reports: 0, createdAt: serverTimestamp(), updatedAt: serverTimestamp(),
      };
      b.set(doc(db, 'reviews', C, 'entries', id), d);
      for (const p of [null, 'p1']) {
        b.set(doc(db, 'courses', C, 'stats', p ? `goa_${p}` : 'goa'), {
          count: increment(1), starSum: increment(4), recommendCount: increment(1),
          campus: 'goa', courseId: C, scope: p ? 'professor' : 'course', professorId: p, touchedBy: id,
        }, { merge: true });
      }
      b.set(doc(db, 'reviewIndex', 'goa'), {
        k: C, c: { [C]: { count: increment(1), starSum: increment(4), recommendCount: increment(1) } },
      }, { merge: true });
      const { stars, recommend, text, term, professorId, helpful, createdAt, updatedAt } = d;
      b.set(doc(db, 'reviews', C, 'campus', 'goa'), {
        k: id, r: { [id]: { stars, recommend, text, term, professorId, helpful, createdAt, updatedAt } },
      }, { merge: true });
      b.set(doc(db, 'heads', 'goa'), { v: Object.fromEntries(paths.map((p) => [p, increment(1)])) }, { merge: true });
      return b.commit();
    };
    await assertFails(post(['reviews']));
    await assertFails(post([`reviews/${C}`]));
    await assertSucceeds(post(['reviews', `reviews/${C}`]));
    const v = (await getDoc(doc(as(STUDENT), 'heads', 'goa'))).data().v;
    if (v[`reviews/${C}`] !== 1) throw new Error(`marker is ${JSON.stringify(v[`reviews/${C}`])}`);
  });

  test('owners and terms: the goa head, which the app moves with the others', async () => {
    const addOwner = (marker) => {
      const db = as(OWNER);
      const b = writeBatch(db);
      const [a, ad] = auditEntry(db, OWNER, 'owners/two@gmail.com', 'all');
      b.set(doc(db, 'owners', 'two@gmail.com'), {
        email: 'two@gmail.com', name: 'Two', active: true, addedBy: { email: OWNER, name: name(OWNER) },
        addedAt: serverTimestamp(), auditId: a.id,
      });
      b.set(a, ad);
      if (marker) for (const c of ['goa', 'hyderabad', 'pilani']) bump(b, db, c, 'owners');
      return b.commit();
    };
    await assertFails(addOwner(false));
    await assertSucceeds(addOwner(true));
    const terms = (who, marker) => {
      const db = as(who);
      const b = writeBatch(db);
      const [a, ad] = auditEntry(db, who, 'config/grantTerms', 'all');
      b.set(doc(db, 'config', 'grantTerms'), { crDays: 150, presidentDays: 365, adminDays: 730, auditId: a.id });
      b.set(a, ad);
      if (marker) for (const c of ['goa', 'hyderabad', 'pilani']) bump(b, db, c, 'terms');
      return b.commit();
    };
    await assertFails(terms(ADMIN, false));
    await assertSucceeds(terms(ADMIN, true));
    await assertFails(terms(OWNER, false));
    await assertSucceeds(terms(OWNER, true));
  });
});
