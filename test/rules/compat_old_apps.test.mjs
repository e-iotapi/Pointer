// The stable app (origin/master) and the beta app (origin/pointer-beta) write
// the same shapes for everything the rules hardening touched (their
// role_store.dart, review_store.dart, contacts.dart and contributor_store.dart
// are identical). Each test replays one old write or read as the legitimate
// user and expects success. Controls at the end show the closed cases stay closed.
import { createHash } from 'node:crypto';
import { describe, test } from 'node:test';
import { assertFails, assertSucceeds } from '@firebase/rules-unit-testing';
import {
  Timestamp, collection, deleteField, doc, getDoc, increment, serverTimestamp, setDoc, writeBatch,
} from 'firebase/firestore';
import { ADMIN, NEVER, OTHER, OWNER, PRES, STUDENT, as, bump, days, grantId, name, putBumped, seed, useEmulator } from './helpers.mjs';

useEmulator();

const C = 'EEE F211';
const hash = (uid, key) => createHash('sha256').update(uid + key).digest('hex');
const S2 = 'f20230999@goa.bits-pilani.ac.in';

function logged(b, db, actor, path, campus = 'goa') {
  const a = doc(collection(db, 'audit'));
  b.set(a, { actor: { email: actor, name: name(actor), role: 'x' }, action: 'grant', path, campus, at: serverTimestamp() });
  return a.id;
}

// ---- people reads by a president (RoleStore.personName) --------------------

describe('compat: people reads by a president', () => {
  test('stable app and beta app: appoint looks up a signed-in person on the president\'s campus, and one who has not signed in', async () => {
    await assertSucceeds(getDoc(doc(as(PRES), 'people', STUDENT)));
    await assertSucceeds(getDoc(doc(as(PRES), 'people', NEVER))); // missing doc: "Can not be found"
    await seed((db) => setDoc(doc(db, 'people', S2), { name: name(S2), campus: 'goa', firstSignIn: 1, lastSeen: 2 }));
    await assertSucceeds(getDoc(doc(as(PRES), 'people', S2))); // a person who signed in again (lastSeen added)
  });
});

// ---- staff entries (RoleStore._writeGrant, _staffInto, handOver, revoke) ----

describe('compat: staff entry writes', () => {
  const cr = { role: 'course', campus: 'goa', scope: 'EEE F211', email: STUDENT };

  /// RoleStore._grantInto + _staffInto: a new or updated grant, its staff entry
  /// (StaffEntry.after: no `reach`), the audit entry and the grants marker.
  function writeGrant(actor, g, { exists, entry, expiresAt }) {
    const db = as(actor);
    const id = grantId(g);
    const b = writeBatch(db);
    const auditId = logged(b, db, actor, `grants/${id}`, g.campus);
    if (exists) {
      b.update(doc(db, 'grants', id), { active: g.active ?? true, expiresAt, auditId });
    } else {
      b.set(doc(db, 'grants', id), {
        active: g.active ?? true, expiresAt, auditId, role: g.role, email: g.email, name: name(g.email),
        campus: g.campus, scope: g.scope, ...(g.programme ? { programme: g.programme } : {}),
        grantedBy: { email: actor, name: name(actor) }, grantedAt: serverTimestamp(),
      });
    }
    b.set(doc(db, 'staff', g.email), {
      email: g.email, name: name(g.email), campus: g.campus, owner: false, admin: false,
      presidentOf: [], courses: [], ...entry, expiresAt: entry.expiresAt ?? expiresAt, lastGrant: id,
    });
    bump(b, db, g.campus, 'grants');
    return b.commit();
  }

  test('stable app and beta app: a president appoints a CR with no staff entry yet', async () => {
    await assertSucceeds(writeGrant(PRES, cr, { exists: false, entry: { courses: ['EEE F211'] }, expiresAt: days(100) }));
  });

  test('stable app and beta app: an admin appoints a president; the entry takes the grant\'s campus', async () => {
    const g = { role: 'dept', campus: 'goa', scope: 'CS', programme: 'A7', email: STUDENT };
    await assertSucceeds(writeGrant(ADMIN, g, { exists: false, entry: { presidentOf: ['CS'] }, expiresAt: days(100) }));
  });

  test('stable app and beta app: renewing a CR keeps the entry\'s campus and takes the later expiry', async () => {
    const first = days(50);
    await writeGrant(PRES, cr, { exists: false, entry: { courses: ['EEE F211'] }, expiresAt: first });
    // Renew: the grant gets a later expiry, and so does the entry (the app keeps the latest).
    await assertSucceeds(writeGrant(PRES, cr, { exists: true, entry: { courses: ['EEE F211'] }, expiresAt: days(100) }));
  });

  test('stable app and beta app: a second, shorter grant leaves the entry\'s expiry alone', async () => {
    const first = days(100);
    await writeGrant(PRES, cr, { exists: false, entry: { courses: ['EEE F211'] }, expiresAt: first });
    const kept = (await getDoc(doc(as(OWNER), 'staff', STUDENT))).data().expiresAt;
    const cr2 = { ...cr, scope: 'INSTR F311' };
    await assertSucceeds(writeGrant(PRES, cr2, {
      exists: false, entry: { courses: ['EEE F211', 'INSTR F311'], expiresAt: kept }, expiresAt: days(40),
    }));
  });

  test('stable app and beta app: revoking a CR keeps the entry\'s expiry', async () => {
    const first = days(100);
    await writeGrant(PRES, cr, { exists: false, entry: { courses: ['EEE F211'] }, expiresAt: first });
    const kept = (await getDoc(doc(as(OWNER), 'staff', STUDENT))).data().expiresAt;
    await assertSucceeds(writeGrant(PRES, { ...cr, active: false }, {
      exists: true, entry: { courses: [], expiresAt: kept }, expiresAt: first,
    }));
  });

  test('stable app and beta app: a president\'s handover writes both entries; the outgoing one keeps its own expiry', async () => {
    const mine = `dept|goa|ELEC|${PRES}`;
    const before = days(100);
    await seed((db) => setDoc(doc(db, 'grants', mine), { expiresAt: before }, { merge: true }));
    const kept = (await getDoc(doc(as(PRES), 'staff', PRES))).data().expiresAt;
    const db = as(PRES);
    const b = writeBatch(db);
    const next = `dept|goa|ELEC|${STUDENT}`;
    const term = days(365);
    b.set(doc(db, 'grants', next), {
      active: true, expiresAt: term, auditId: logged(b, db, PRES, `grants/${next}`), role: 'dept', email: STUDENT,
      name: name(STUDENT), campus: 'goa', scope: 'ELEC', programme: 'A3',
      grantedBy: { email: PRES, name: name(PRES) }, grantedAt: serverTimestamp(),
    });
    b.set(doc(db, 'staff', STUDENT), {
      email: STUDENT, name: name(STUDENT), campus: 'goa', owner: false, admin: false,
      presidentOf: ['ELEC'], courses: [], expiresAt: term, lastGrant: next,
    });
    b.update(doc(db, 'grants', mine), {
      expiresAt: days(19.9), handedTo: STUDENT, expiresBefore: before, auditId: logged(b, db, PRES, `grants/${mine}`),
    });
    b.set(doc(db, 'staff', PRES), {
      email: PRES, name: name(PRES), campus: 'goa', owner: false, admin: false,
      presidentOf: ['ELEC'], courses: [], expiresAt: kept, lastGrant: mine,
    });
    bump(b, db, 'goa', 'grants');
    await assertSucceeds(b.commit());
  });
});

// ---- review counters (ReviewStore.save, hide, unhide) ----------------------

describe('compat: review writes', () => {
  const entry = (extra = {}) => ({
    courseId: C, department: 'ELEC', stars: 4, recommend: true, text: 'Good', campus: 'goa',
    term: '2025-26-2', professorId: 'p1', hidden: false, helpful: 0, reports: 0,
    createdAt: serverTimestamp(), updatedAt: serverTimestamp(), ...extra,
  });

  /// ReviewStore._count: the course counter, and the professor's when there is one.
  function count(b, db, id, professorId, { c, s, r }) {
    for (const p of [null, ...(professorId ? [professorId] : [])]) {
      b.set(doc(db, 'courses', C, 'stats', p ? `goa_${p}` : 'goa'), {
        count: increment(c), starSum: increment(s), recommendCount: increment(r),
        campus: 'goa', courseId: C, scope: p ? 'professor' : 'course', professorId: p, touchedBy: id,
      }, { merge: true });
    }
    bump(b, db, 'goa', 'reviews');
    b.set(doc(db, 'reviewIndex', 'goa'), {
      k: C, c: { [C]: { count: increment(c), starSum: increment(s), recommendCount: increment(r) } },
    }, { merge: true });
  }

  const mirror = (b, db, id, e) => {
    b.set(doc(db, 'reviews', C, 'campus', 'goa'), { k: id, r: { [id]: e } }, { merge: true });
    bump(b, db, 'goa', `reviews/${C}`);
  };

  const seedProfs = () => seed(async (db) => {
    await setDoc(doc(db, 'professors', 'p1'), { name: 'p1', campus: 'goa', department: 'ELEC' });
  });

  async function create(who, professorId) {
    const db = as(who);
    const id = hash(who, C);
    const e = entry({ professorId, grade: 'A' });
    const b = writeBatch(db);
    b.set(doc(db, 'reviews', C, 'entries', id), e);
    count(b, db, id, professorId, { c: 1, s: 4, r: 1 });
    mirror(b, db, id, { stars: 4, recommend: true, text: 'Good', grade: 'A', term: '2025-26-2', professorId, helpful: 0, createdAt: serverTimestamp(), updatedAt: serverTimestamp() });
    return b.commit();
  }

  test('stable app and beta app: a review on create, with and without a professor', async () => {
    await seedProfs();
    await assertSucceeds(create(STUDENT, 'p1'));
    await assertSucceeds(create(S2, null));
  });

  /// A shown review with its counters and its campus-doc copy, as the app left them.
  // The app keeps a review's dates and its copy's the same (to the millisecond after an unhide).
  const AT = Timestamp.fromMillis(Date.now() - 60000);
  const seedReview = (who, professorId, { grade = 'A', marks = null } = {}) => seed(async (db) => {
    const id = hash(who, C);
    const g = { ...(grade ? { grade } : {}), ...(marks == null ? {} : { marks }) };
    await setDoc(doc(db, 'professors', 'p1'), { name: 'p1', campus: 'goa', department: 'ELEC' });
    await setDoc(doc(db, 'reviews', C, 'entries', id), entry({
      professorId, ...g, createdAt: AT, updatedAt: AT,
    }));
    const stat = { count: 1, starSum: 4, recommendCount: 1, campus: 'goa', courseId: C, touchedBy: id };
    await setDoc(doc(db, 'courses', C, 'stats', 'goa'), { ...stat, scope: 'course', professorId: null });
    if (professorId) await setDoc(doc(db, 'courses', C, 'stats', `goa_${professorId}`), { ...stat, scope: 'professor', professorId });
    await setDoc(doc(db, 'reviews', C, 'campus', 'goa'), {
      k: id, r: { [id]: { stars: 4, recommend: true, text: 'Good', ...g, term: '2025-26-2', professorId, helpful: 0, createdAt: AT, updatedAt: AT } },
    });
  });

  for (const professorId of ['p1', null]) {
    test(`stable app and beta app: the author edits a shown review (professor ${professorId ?? 'none'})`, async () => {
      await seedReview(STUDENT, professorId);
      const db = as(STUDENT);
      const id = hash(STUDENT, C);
      const b = writeBatch(db);
      b.update(doc(db, 'reviews', C, 'entries', id), {
        stars: 2, recommend: false, text: deleteField(), grade: 'B', marks: deleteField(), updatedAt: serverTimestamp(),
      });
      mirror(b, db, id, { stars: 2, recommend: false, text: deleteField(), grade: 'B', marks: deleteField(), updatedAt: serverTimestamp() });
      count(b, db, id, professorId, { c: 0, s: -2, r: -1 });
      await assertSucceeds(b.commit());
    });
  }

  /// ReviewStore._moderate: the president's batch (audit entry, entry update, campus copy, counters).
  /// [shown] is what unhide writes back into the campus copy (grade and marks when the review has them).
  const moderateAs = (id, professorId, shown) => (change, summary, sign) => {
    const db = as(PRES);
    const b = writeBatch(db);
    const auditId = logged(b, db, PRES, `reviews/${C}/entries/${id}`);
    b.update(doc(db, 'reviews', C, 'entries', id), { ...change, auditId, moderatedAt: serverTimestamp() });
    mirror(b, db, id, sign < 0 ? deleteField() : {
      stars: 4, recommend: true, text: 'Good', ...shown, term: '2025-26-2', professorId, helpful: 0,
      createdAt: AT, updatedAt: AT,
    });
    count(b, db, id, professorId, { c: sign, s: sign * 4, r: sign });
    return b.commit();
  };

  for (const professorId of ['p1', null]) {
    test(`stable app and beta app: a president hides, then unhides, a review (professor ${professorId ?? 'none'})`, async () => {
      await seedReview(STUDENT, professorId, { grade: null }); // the old unhide's campus copy carries no grade
      const id = hash(STUDENT, C);
      const moderate = moderateAs(id, professorId, {});
      await assertSucceeds(moderate({ hidden: true, reason: 'Names a person', hiddenBy: { email: PRES, name: name(PRES) } }, 'hide', -1));
      await assertSucceeds(moderate({ hidden: false }, 'unhide', 1));
    });
  }

  test('stable app and beta app: a president hides, then unhides, a review that has a grade and marks', async () => {
    await seedReview(STUDENT, 'p1', { grade: 'A', marks: 82 });
    const id = hash(STUDENT, C);
    const moderate = moderateAs(id, 'p1', { grade: 'A', marks: 82 });
    await assertSucceeds(moderate({ hidden: true, reason: 'Names a person', hiddenBy: { email: PRES, name: name(PRES) } }, 'hide', -1));
    await assertSucceeds(moderate({ hidden: false }, 'unhide', 1));
  });
});

// ---- the five isBits() writes (a verified Google sign-in) ------------------

describe('compat: student writes', () => {
  test('stable app and beta app: a president saves a directory entry and its campus copy (saveProfile)', async () => {
    const until = (await getDoc(doc(as(PRES), 'grants', `dept|goa|ELEC|${PRES}`))).data().expiresAt;
    const db = as(PRES);
    const entry = {
      name: name(PRES), campus: 'goa', email: PRES, updatedAt: serverTimestamp(),
      roles: [{ role: 'dept', scope: 'ELEC', programme: 'A3', until }],
    };
    const b = writeBatch(db);
    b.set(doc(db, 'directory', PRES), entry);
    b.set(doc(db, 'repIndex', 'goa'), { k: PRES, p: { [PRES]: entry } });
    bump(b, db, 'goa', 'staff');
    bump(b, db, 'goa', 'reps');
    await assertSucceeds(b.commit());
  });

  test('stable app and beta app: a student offers to be CR (volunteer)', async () => {
    const db = as(STUDENT);
    await assertSucceeds(putBumped(db, 'goa', 'volunteers/ELEC', doc(db, 'volunteers', `goa|${C}|${STUDENT}`), {
      name: name(STUDENT), email: STUDENT, campus: 'goa', courseId: C, dept: 'ELEC', term: '2026-27-1',
      open: true, createdAt: serverTimestamp(),
    }));
  });

  test('stable app and beta app: apply with no username field passes if the user holds a username, is refused if not', async () => {
    const db = as(STUDENT);
    const req = { name: name(STUDENT), email: STUDENT, campus: 'goa', dept: 'ELEC', status: 'pending', createdAt: serverTimestamp() };
    const ref = doc(db, 'contributorRequests', `goa|ELEC|${STUDENT}`);
    await assertFails(putBumped(db, 'goa', 'contributorRequests/ELEC', ref, req));
    await seed((d) => setDoc(doc(d, 'contributors', STUDENT), { username: 'stud', campus: 'goa', points: 0 }));
    await assertSucceeds(putBumped(db, 'goa', 'contributorRequests/ELEC', ref, req));
  });

  test('beta app: apply with the username field passes', async () => {
    await seed((d) => setDoc(doc(d, 'contributors', STUDENT), { username: 'stud', campus: 'goa', points: 0 }));
    const db = as(STUDENT);
    await assertSucceeds(putBumped(db, 'goa', 'contributorRequests/ELEC', doc(db, 'contributorRequests', `goa|ELEC|${STUDENT}`), {
      name: name(STUDENT), email: STUDENT, campus: 'goa', dept: 'ELEC', status: 'pending', createdAt: serverTimestamp(), username: 'stud',
    }));
  });
});

// ---- controls: the closed cases stay closed --------------------------------

describe('compat controls', () => {
  test('a president still cannot read another campus\'s people, or sign in unverified and write', async () => {
    await assertFails(getDoc(doc(as(PRES), 'people', OTHER)));
    const db = as(STUDENT, { verified: false });
    await assertFails(putBumped(db, 'goa', 'volunteers/ELEC', doc(db, 'volunteers', `goa|${C}|${STUDENT}`), {
      name: name(STUDENT), email: STUDENT, campus: 'goa', courseId: C, dept: 'ELEC', term: '2026-27-1',
      open: true, createdAt: serverTimestamp(),
    }));
  });
});
