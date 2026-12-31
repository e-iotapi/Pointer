// firestore.rules for reviews: hashed ids, counters checked by delta, votes,
// reports and hide-only moderation (docs/topics/03_roles_and_rules.md).
import { createHash } from 'node:crypto';
import { describe, test } from 'node:test';
import { assertFails, assertSucceeds } from '@firebase/rules-unit-testing';
import {
  collection, collectionGroup, deleteDoc, deleteField, doc, getDoc, getDocs, increment, limit, orderBy, query, serverTimestamp, setDoc, where, writeBatch,
} from 'firebase/firestore';
import { ADMIN, ADMIN_GOA, adminGoa, OTHER, PRES, STUDENT, as, bump, env, name, seed, useEmulator } from './helpers.mjs';

useEmulator();

const C = 'EEE F211';
const S2 = 'f20230999@goa.bits-pilani.ac.in';
const hash = (uid, key) => createHash('sha256').update(uid + key).digest('hex');

// Professors on a campus; a review can name any of them, whatever the term.
async function professors(ids = ['p1'], campus = 'goa') {
  await seed(async (db) => {
    for (const p of ids) await setDoc(doc(db, 'professors', p), { name: p, campus, department: 'ELEC' });
  });
}

function count(b, db, reviewId, d, dc, ds, dr, ix = true) {
  for (const p of [null, d.professorId].filter((x, i) => i == 0 || x)) {
    b.set(doc(db, 'courses', C, 'stats', p ? `goa_${p}` : 'goa'), {
      count: increment(dc), starSum: increment(ds), recommendCount: increment(dr),
      campus: 'goa', courseId: C, scope: p ? 'professor' : 'course', professorId: p, touchedBy: reviewId,
    }, { merge: true });
  }
  if (ix) index(b, db, dc, ds, dr);
}

function index(b, db, dc, ds, dr, course = C) {
  b.set(doc(db, 'reviewIndex', 'goa'), {
    k: course,
    c: { [course]: { count: increment(dc), starSum: increment(ds), recommendCount: increment(dr) } },
  }, { merge: true });
  bump(b, db, 'goa', 'reviews');
}

function mirror(b, db, id, entry) {
  b.set(doc(db, 'reviews', C, 'campus', 'goa'), { k: id, r: { [id]: entry } }, { merge: true });
  bump(b, db, 'goa', `reviews/${C}`);
}

function post(db, who, extra = {}, { dc = 1, ds, dr, m = {} } = {}) {
  const id = hash(who, C);
  const d = {
    courseId: C, department: 'ELEC', stars: 4, recommend: true, text: 'Good', campus: 'goa', term: '2025-26-2',
    professorId: 'p1', hidden: false, helpful: 0, reports: 0, createdAt: serverTimestamp(), updatedAt: serverTimestamp(),
    ...extra,
  };
  for (const k in d) if (d[k] === undefined) delete d[k];
  const b = writeBatch(db);
  b.set(doc(db, 'reviews', C, 'entries', id), d);
  count(b, db, id, d, dc, ds ?? d.stars, dr ?? (d.recommend ? 1 : 0));
  if (m) {
    const { stars, recommend, text, term, professorId, helpful, createdAt, updatedAt, grade, marks } = d;
    const g = { ...(grade === undefined ? {} : { grade }), ...(marks === undefined ? {} : { marks }) };
    mirror(b, db, id, { stars, recommend, text, term, professorId, helpful, createdAt, updatedAt, ...g, ...m });
  }
  return b.commit();
}

describe('reviews', () => {
  test('one per person, naming a real professor, counters moved exactly', async () => {
    await professors();
    await assertFails(post(as(STUDENT), STUDENT, {}, { ds: 5 }));
    await assertFails(post(as(STUDENT), STUDENT, { professorId: 'p9' }));
    await assertFails(post(as(OTHER), OTHER, { campus: 'goa' }));
    await assertSucceeds(post(as(STUDENT), STUDENT));
    await assertFails(post(as(STUDENT), STUDENT));
    const s = await getDoc(doc(as(STUDENT), 'courses', C, 'stats', 'goa'));
    if (s.data().count !== 1 || s.data().starSum !== 4) throw new Error('bad counter');
  });

  test('grade is optional on create, but from the list when given; ND is valid', async () => {
    await professors();
    await assertFails(post(as(STUDENT), STUDENT, { grade: 'F' }));
    await assertFails(post(as(STUDENT), STUDENT, { grade: 5 }));
    await assertSucceeds(post(as(STUDENT), STUDENT, { grade: undefined }));
    await assertFails(post(as(STUDENT), STUDENT, { grade: 'B' }));
  });

  test('review without grade still allowed', async () => {
    await professors();
    await assertSucceeds(post(as(STUDENT), STUDENT));
  });

  test('grade ND', async () => {
    await professors();
    await assertSucceeds(post(as(STUDENT), STUDENT, { grade: 'ND' }));
  });

  test('marks are optional, 0 to 1000, and mirrored with the grade', async () => {
    await professors();
    await assertFails(post(as(STUDENT), STUDENT, { marks: -1 }));
    await assertFails(post(as(STUDENT), STUDENT, { marks: 1001 }));
    await assertFails(post(as(STUDENT), STUDENT, { marks: '80' }));
    await assertFails(post(as(STUDENT), STUDENT, { marks: 80 }, { m: { marks: 79 } }));
    await assertFails(post(as(STUDENT), STUDENT, { marks: 80 }, { m: { grade: 'A' } }));
    await assertSucceeds(post(as(STUDENT), STUDENT, { marks: 80.5 }));
    const s = await getDoc(doc(as(STUDENT), 'courses', C, 'stats', 'goa'));
    if (s.data().count !== 1 || s.data().starSum !== 4) throw new Error('bad counter');
  });

  test('an old review without a grade can be edited, and gain one', async () => {
    await professors();
    const id = hash(STUDENT, C);
    await seed(async (db) => {
      await setDoc(doc(db, 'reviews', C, 'entries', id), {
        courseId: C, department: 'ELEC', stars: 4, recommend: true, campus: 'goa', term: '2025-26-2',
        professorId: 'p1', hidden: false, helpful: 0, reports: 0, createdAt: new Date(), updatedAt: new Date(),
      });
    });
    const db = as(STUDENT);
    const b = writeBatch(db);
    b.update(doc(db, 'reviews', C, 'entries', id), { grade: 'A-', marks: 90, updatedAt: serverTimestamp() });
    count(b, db, id, { professorId: 'p1' }, 0, 0, 0);
    await assertSucceeds(b.commit());
  });

  test('no professor named: null, counted for the course only', async () => {
    await professors([]);
    await assertFails(post(as(STUDENT), STUDENT));
    await assertSucceeds(post(as(STUDENT), STUDENT, { professorId: null }));
  });

  test('any term, offered or not, names any professor on the campus', async () => {
    await professors(['p1']);
    await professors(['p2'], 'pilani');
    await assertFails(post(as(STUDENT), STUDENT, { professorId: 'p2', term: '2019-20-1' }));
    await assertSucceeds(post(as(STUDENT), STUDENT, { term: '2019-20-1' }));
  });

  test('the campus index moves with the course counter, never alone', async () => {
    await professors();
    await assertSucceeds(post(as(STUDENT), STUDENT));
    const ix = await getDoc(doc(as(STUDENT), 'reviewIndex', 'goa'));
    if (ix.data().c[C].count !== 1 || ix.data().c[C].starSum !== 4) throw new Error('bad index');
    const db = as(STUDENT);
    const alone = writeBatch(db);
    index(alone, db, 5, 20, 5);
    await assertFails(alone.commit());
    await assertFails(getDoc(doc(as(OTHER), 'reviewIndex', 'goa')));
  });

  test('the index entry must match its own course', async () => {
    await professors();
    const db = as(STUDENT);
    const id = hash(STUDENT, C);
    const b = writeBatch(db);
    const d = {
      courseId: C, department: 'ELEC', stars: 4, recommend: true, campus: 'goa', term: '2025-26-2',
      professorId: 'p1', hidden: false, helpful: 0, reports: 0, createdAt: serverTimestamp(), updatedAt: serverTimestamp(),
    };
    b.set(doc(db, 'reviews', C, 'entries', id), d);
    count(b, db, id, d, 1, 4, 1, false);
    index(b, db, 1, 4, 1, 'CS F111');
    await assertFails(b.commit());
  });

  test('the campus copy mirrors the review exactly, only there', async () => {
    await professors();
    await assertFails(post(as(STUDENT), STUDENT, {}, { m: { stars: 5 } }));
    await assertFails(post(as(STUDENT), STUDENT, {}, { m: { helpful: 3 } }));
    await assertSucceeds(post(as(STUDENT), STUDENT));
    const db = as(S2);
    const b = writeBatch(db);
    mirror(b, db, hash(STUDENT, C), { stars: 1 });
    await assertFails(b.commit());
    await assertSucceeds(getDoc(doc(as(S2), 'reviews', C, 'campus', 'goa')));
    await assertFails(getDoc(doc(as(OTHER), 'reviews', C, 'campus', 'goa')));
  });

  test('the term is short text, on the review and its campus copy', async () => {
    await professors();
    for (const term of [5, null, { a: 1 }, ['x'], 'x'.repeat(21)]) await assertFails(post(as(STUDENT), STUDENT, { term }));
    await assertFails(post(as(STUDENT), STUDENT, { term: undefined }, { m: null }));
    await assertSucceeds(post(as(STUDENT), STUDENT, { term: '2025-26-2' }));
  });

  test('the campus copy has known fields with the right types', async () => {
    await professors();
    const bad = [{ createdAt: 'yesterday' }, { updatedAt: { a: 1 } }, { createdAt: 0 }, { updatedAt: null }, { createdAt: new Date(0) }, { extra: 1 }, { hidden: false }];
    for (const m of bad) await assertFails(post(as(STUDENT), STUDENT, {}, { m }));
    await assertSucceeds(post(as(STUDENT), STUDENT));
  });

  test('nobody moves the dates of a review on its campus copy; a vote after an unhide still counts', async () => {
    await professors();
    await post(as(STUDENT), STUDENT);
    const id = hash(STUDENT, C);
    const own = (await getDoc(doc(as(STUDENT), 'reviews', C, 'entries', id))).data();
    for (const entry of [{ createdAt: new Date(0) }, { updatedAt: serverTimestamp() }, { createdAt: deleteField() }]) {
      const db = as(S2);
      const b = writeBatch(db);
      mirror(b, db, id, entry);
      await assertFails(b.commit());
    }
    // The app keeps milliseconds: what an unhide writes back.
    const ms = (t) => new Date(t.toMillis());
    await seed((db) => setDoc(doc(db, 'reviews', C, 'campus', 'goa'), { r: { [id]: { createdAt: ms(own.createdAt), updatedAt: ms(own.updatedAt) } } }, { merge: true }));
    const db = as(S2);
    const b = writeBatch(db);
    b.set(doc(db, 'reviews', C, 'entries', id, 'votes', hash(S2, id)), { createdAt: serverTimestamp() });
    b.update(doc(db, 'reviews', C, 'entries', id), { helpful: increment(1) });
    mirror(b, db, id, { helpful: increment(1) });
    await assertSucceeds(b.commit());
  });

  test('a copy whose stored dates differ from the review still takes a vote', async () => {
    await professors();
    await post(as(STUDENT), STUDENT);
    const id = hash(STUDENT, C);
    await seed((db) => setDoc(doc(db, 'reviews', C, 'campus', 'goa'), { r: { [id]: { createdAt: 5, updatedAt: null } } }, { merge: true }));
    const db = as(S2);
    const b = writeBatch(db);
    b.set(doc(db, 'reviews', C, 'entries', id, 'votes', hash(S2, id)), { createdAt: serverTimestamp() });
    b.update(doc(db, 'reviews', C, 'entries', id), { helpful: increment(1) });
    mirror(b, db, id, { helpful: increment(1) });
    await assertSucceeds(b.commit());
  });

  test('the course of a review has a course code', async () => {
    const junk = 'not a course';
    const id = hash(STUDENT, junk);
    const db = as(STUDENT);
    const b = writeBatch(db);
    b.set(doc(db, 'reviews', junk, 'entries', id), {
      courseId: junk, department: 'GEN', stars: 4, recommend: true, campus: 'goa', term: '2025-26-2',
      professorId: null, hidden: false, helpful: 0, reports: 0, createdAt: serverTimestamp(), updatedAt: serverTimestamp(),
    });
    b.set(doc(db, 'courses', junk, 'stats', 'goa'), {
      count: 1, starSum: 4, recommendCount: 1, campus: 'goa', courseId: junk, scope: 'course', professorId: null, touchedBy: id,
    });
    await assertFails(b.commit());
  });

  test('the imported class averages stay as the import left them', async () => {
    await professors();
    const base = { '2024-25-1': { g: 8, gn: 3, m: 64, t: 100, mn: 2 } };
    await seed((db) => setDoc(doc(db, 'reviews', C, 'campus', 'goa'), { k: 'rebuild', r: {}, base }));
    await assertSucceeds(post(as(STUDENT), STUDENT));
    const db = as(S2);
    const b = writeBatch(db);
    b.set(doc(db, 'reviews', C, 'campus', 'goa'), { base: { '2024-25-1': { g: 10, gn: 3 } } }, { merge: true });
    bump(b, db, 'goa', `reviews/${C}`);
    await assertFails(b.commit());
    const fresh = writeBatch(db);
    fresh.set(doc(db, 'reviews', 'CS F111', 'campus', 'goa'), { k: 'x', r: {}, base });
    bump(fresh, db, 'goa', 'reviews/CS F111');
    await assertFails(fresh.commit());
  });

  test('a token with an unverified address writes and edits no review', async () => {
    await professors();
    await assertFails(post(as(STUDENT, { verified: false }), STUDENT));
    await assertSucceeds(post(as(STUDENT), STUDENT));
    const db = as(STUDENT, { verified: false });
    const b = writeBatch(db);
    b.update(doc(db, 'reviews', C, 'entries', hash(STUDENT, C)), { stars: 2, updatedAt: serverTimestamp() });
    count(b, db, hash(STUDENT, C), { professorId: 'p1' }, 0, -2, 0);
    await assertFails(b.commit());
  });

  test('a counter moves only beside the review it counts', async () => {
    await professors(['p1', 'p2']);
    const id = hash(STUDENT, C);
    const stray = (statsId) => {
      const db = as(STUDENT);
      const d = {
        courseId: C, department: 'ELEC', stars: 4, recommend: true, text: 'Good', campus: 'goa', term: '2025-26-2',
        professorId: 'p1', hidden: false, helpful: 0, reports: 0, createdAt: serverTimestamp(), updatedAt: serverTimestamp(),
      };
      const b = writeBatch(db);
      b.set(doc(db, 'reviews', C, 'entries', id), d);
      count(b, db, id, d, 1, 4, 1);
      b.set(doc(db, 'courses', C, 'stats', statsId), {
        count: increment(1), starSum: increment(4), recommendCount: increment(1),
        campus: 'goa', courseId: C, scope: 'course', professorId: null, touchedBy: id,
      }, { merge: true });
      return b.commit();
    };
    await assertFails(stray('hyderabad'));
    await assertFails(stray('goa_p2'));
  });

  test('an author edit of a hidden review moves no counter', async () => {
    await professors();
    const id = hash(STUDENT, C);
    await seed(async (db) => {
      await setDoc(doc(db, 'reviews', C, 'entries', id), {
        courseId: C, department: 'ELEC', stars: 4, recommend: true, text: 'Good', campus: 'goa', term: '2025-26-2',
        professorId: 'p1', hidden: true, helpful: 0, reports: 0, createdAt: new Date(), updatedAt: new Date(),
      });
    });
    const db = as(STUDENT);
    const edit = (counted) => {
      const b = writeBatch(db);
      b.update(doc(db, 'reviews', C, 'entries', id), { stars: 2, updatedAt: serverTimestamp() });
      if (counted) count(b, db, id, { professorId: 'p1' }, 0, -2, 0);
      return b.commit();
    };
    await assertFails(edit(true));
    await assertSucceeds(edit(false));
  });

  test('counters cannot be written on their own', async () => {
    await assertFails(setDoc(doc(as(STUDENT), 'courses', C, 'stats', 'goa'), {
      count: 100, starSum: 500, recommendCount: 100, campus: 'goa', courseId: C, scope: 'course', professorId: null, touchedBy: 'x',
    }));
  });

  test('edit by difference; nobody deletes, the author included', async () => {
    await professors();
    await post(as(STUDENT), STUDENT);
    const db = as(STUDENT);
    const id = hash(STUDENT, C);
    const edit = (ds) => {
      const b = writeBatch(db);
      b.update(doc(db, 'reviews', C, 'entries', id), { stars: 2, updatedAt: serverTimestamp() });
      count(b, db, id, { professorId: 'p1' }, 0, ds, 0);
      return b.commit();
    };
    await assertFails(edit(-1));
    await assertSucceeds(edit(-2));
    const del = (dc) => {
      const b = writeBatch(db);
      b.delete(doc(db, 'reviews', C, 'entries', id));
      count(b, db, id, { professorId: 'p1' }, dc, -2, -1);
      return b.commit();
    };
    await assertFails(del(0));
    await assertFails(del(-1));
  });

  test('helpful once per person; hidden reviews stay hidden from students', async () => {
    await professors();
    await post(as(STUDENT), STUDENT);
    const id = hash(STUDENT, C);
    const vote = (who, by = 1) => {
      const db = as(who);
      const b = writeBatch(db);
      b.set(doc(db, 'reviews', C, 'entries', id, 'votes', hash(who, id)), { createdAt: serverTimestamp() });
      b.update(doc(db, 'reviews', C, 'entries', id), { helpful: increment(by) });
      mirror(b, db, id, { helpful: increment(by) });
      return b.commit();
    };
    await assertFails(vote(S2, 5));
    await assertSucceeds(vote(S2));
    await assertFails(vote(S2));

    const listed = (who) => getDocs(query(collection(as(who), 'reviews', C, 'entries'),
      where('campus', '==', 'goa'), where('hidden', '==', false)));
    await assertSucceeds(listed(S2));
    await assertFails(getDocs(query(collection(as(S2), 'reviews', C, 'entries'), where('campus', '==', 'goa'))));
  });

  test('a president in scope hides with a reason, logged; counters come off', async () => {
    await professors();
    await post(as(STUDENT), STUDENT);
    const id = hash(STUDENT, C);
    const hide = (who, { reason = 'Names a person', dc = -1 } = {}) => {
      const db = as(who);
      const b = writeBatch(db);
      const a = doc(collection(db, 'audit'));
      b.update(doc(db, 'reviews', C, 'entries', id), {
        hidden: true, reason, hiddenBy: { email: who, name: name(who) }, auditId: a.id, moderatedAt: serverTimestamp(),
      });
      b.set(a, { actor: { email: who, name: name(who), role: 'test' }, action: 'hide', path: `reviews/${C}/entries/${id}`, campus: 'goa', at: serverTimestamp() });
      count(b, db, id, { professorId: 'p1' }, dc, -4 * -dc, -1 * -dc);
      mirror(b, db, id, deleteField());
      return b.commit();
    };
    await assertFails(hide(S2));
    await assertFails(hide(PRES, { reason: '' }));
    await assertFails(hide(PRES, { dc: 0 }));
    await assertSucceeds(hide(PRES));
    const m = await getDoc(doc(as(S2), 'reviews', C, 'campus', 'goa'));
    if (id in m.data().r) throw new Error('hidden review still mirrored');
    await assertFails(getDoc(doc(as(S2), 'reviews', C, 'entries', id)));
    // The author can still read their own, hidden or not.
    await assertSucceeds(getDoc(doc(as(STUDENT), 'reviews', C, 'entries', id)));
    // Never a delete by a moderator.
    await assertFails(deleteDoc(doc(as(PRES), 'reviews', C, 'entries', id)));
  });

  // Keep: the reports were looked at and the review stays (ReviewStore.keep).
  const keep = (who, { also, change = {} } = {}) => {
    const db = as(who);
    const id = hash(STUDENT, C);
    const b = writeBatch(db);
    const a = doc(collection(db, 'audit'));
    b.update(doc(db, 'reviews', C, 'entries', id), { reports: 0, auditId: a.id, moderatedAt: serverTimestamp(), ...change });
    b.set(a, { actor: { email: who, name: name(who), role: 'test' }, action: 'keep', path: `reviews/${C}/entries/${id}`, campus: 'goa', at: serverTimestamp() });
    also?.(b, db, id);
    return b.commit();
  };
  const stat = (s, d) => (b, db, id) => b.set(doc(db, 'courses', C, 'stats', s), {
    campus: 'goa', courseId: C, scope: 'course', professorId: null, touchedBy: id, ...d,
  }, { merge: true });

  test('Keep moves no counter', async () => {
    await professors();
    await post(as(STUDENT), STUDENT);
    await assertFails(keep(PRES, { also: stat('goa', { count: 5 }) }));
    await assertFails(keep(PRES, { also: stat('goa', { starSum: increment(1) }) }));
    await assertFails(keep(PRES, { also: stat('goa_p1', { recommendCount: 0 }) }));
    await assertFails(keep(S2));
    await assertFails(keep(PRES, { change: { reports: 'none' } }));
    await assertSucceeds(keep(PRES));
  });

  test('Keep works when the course has no counter yet, and makes none', async () => {
    await seed((db) => setDoc(doc(db, 'reviews', C, 'entries', hash(STUDENT, C)), {
      courseId: C, department: 'ELEC', stars: 4, recommend: true, campus: 'goa', term: '2025-26-2',
      hidden: false, helpful: 0, reports: 2, createdAt: new Date(), updatedAt: new Date(),
    }));
    await assertFails(keep(PRES, { also: stat('goa', { count: 5, starSum: 25, recommendCount: 5 }) }));
    await assertSucceeds(keep(PRES));
  });

  test('an admin hides a review on their own campus only; a student cannot', async () => {
    await adminGoa();
    await professors();
    await post(as(STUDENT), STUDENT);
    const id = hash(STUDENT, C);
    const hide = (who) => {
      const db = as(who);
      const b = writeBatch(db);
      const a = doc(collection(db, 'audit'));
      b.update(doc(db, 'reviews', C, 'entries', id), {
        hidden: true, reason: 'Names a person', hiddenBy: { email: who, name: name(who) }, auditId: a.id, moderatedAt: serverTimestamp(),
      });
      b.set(a, { actor: { email: who, name: name(who), role: 'test' }, action: 'hide', path: `reviews/${C}/entries/${id}`, campus: 'goa', at: serverTimestamp() });
      count(b, db, id, { professorId: 'p1' }, -1, -4, -1);
      mirror(b, db, id, deleteField());
      return b.commit();
    };
    await assertFails(hide(S2));
    // ADMIN is on Pilani, the review on Goa.
    await assertFails(hide(ADMIN));
    await assertFails(getDoc(doc(as(ADMIN), 'reviews', C, 'entries', id)));
    await assertSucceeds(hide(ADMIN_GOA));
    await assertSucceeds(getDoc(doc(as(ADMIN_GOA), 'reviews', C, 'entries', id)));
  });
});

describe('review counters across courses', () => {
  test('anyone signed in lists a campus\'s most reviewed', async () => {
    const q = (db) => query(collectionGroup(db, 'stats'),
      where('campus', '==', 'goa'), where('scope', '==', 'course'),
      orderBy('count', 'desc'), limit(10));
    await assertSucceeds(getDocs(q(as(STUDENT))));
    await assertFails(getDocs(q(env.unauthenticatedContext().firestore())));
  });

  test('a query across courses names a limit, 50 at most; one course needs none', async () => {
    const db = as(STUDENT);
    const across = (...c) => getDocs(query(collectionGroup(db, 'stats'), where('campus', '==', 'goa'), ...c));
    await assertSucceeds(across(limit(50)));
    await assertFails(across(limit(51)));
    await assertFails(across());
    // ReviewStore.byProfessor, on the stable app too.
    await assertSucceeds(getDocs(query(collection(db, 'courses', C, 'stats'), where('campus', '==', 'goa'), where('scope', '==', 'professor'))));
  });
});
