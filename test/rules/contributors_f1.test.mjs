// QA-11/24 rules (F1): a contributor request may carry the applicant's
// username (the one on their contributors doc); owners and admins list a
// whole campus's pending requests.
import { beforeEach, describe, test } from 'node:test';
import { assertFails, assertSucceeds } from '@firebase/rules-unit-testing';
import { collection, doc, getDocs, increment, query, serverTimestamp, setDoc, where, writeBatch } from 'firebase/firestore';
import { ADMIN, ADMIN_GOA, OTHER, OWNER, PRES, STUDENT, adminGoa, as, name, seed, useEmulator } from './helpers.mjs';

useEmulator();
beforeEach(() => adminGoa());

const HYD_PRES = 'f20230803@hyderabad.bits-pilani.ac.in';

function applyWith(db, e, { username, claim = 'cee', claimDoc = true, dept = 'ELEC' } = {}) {
  const b = writeBatch(db);
  if (claim) {
    b.set(doc(db, 'usernames', `goa|${claim}`), { email: e, claimedAt: serverTimestamp() });
    if (claimDoc) b.set(doc(db, 'contributors', e), { username: claim, campus: 'goa', points: 0, d: dept });
  }
  b.set(doc(db, 'contributorRequests', `goa|${dept}|${e}`), {
    name: name(e), email: e, campus: 'goa', dept, status: 'pending', createdAt: serverTimestamp(),
    ...(username === undefined ? {} : { username }),
  });
  b.set(doc(db, 'heads', 'goa'), { v: { [`contributorRequests/${dept}`]: increment(1) } }, { merge: true });
  return b.commit();
}

describe('the request carries the username', () => {
  test('the claimed username passes', async () => {
    await assertSucceeds(applyWith(as(STUDENT), STUDENT, { username: 'cee' }));
  });
  test('a different username fails', async () => {
    await assertFails(applyWith(as(STUDENT), STUDENT, { username: 'dee' }));
  });
  test('a username with no contributors doc fails', async () => {
    await assertFails(applyWith(as(STUDENT), STUDENT, { username: 'cee', claim: null }));
    await assertFails(applyWith(as(STUDENT), STUDENT, { username: 'cee', claimDoc: false }));
  });
  test('no username key: passes when the doc already holds one, or the batch sets it', async () => {
    await seed((db) => setDoc(doc(db, 'contributors', STUDENT), { username: 'cee', campus: 'goa', points: 0 }));
    await assertSucceeds(applyWith(as(STUDENT), STUDENT, { claim: null }));
  });
  test('no username key passes when the same batch sets the username', async () => {
    await assertSucceeds(applyWith(as(STUDENT), STUDENT));
  });
  test('no username key fails when the doc has no username or does not exist', async () => {
    await assertFails(applyWith(as(STUDENT), STUDENT, { claim: null }));
    await seed((db) => setDoc(doc(db, 'contributors', STUDENT), { campus: 'goa', points: 0 }));
    await assertFails(applyWith(as(STUDENT), STUDENT, { claim: null }));
  });
  test('a username field that differs from the doc fails', async () => {
    await seed((db) => setDoc(doc(db, 'contributors', STUDENT), { username: 'cee', campus: 'goa', points: 0 }));
    await assertFails(applyWith(as(STUDENT), STUDENT, { username: 'dee', claim: null }));
  });
  test('username null fails, even beside a doc with a username', async () => {
    await seed((db) => setDoc(doc(db, 'contributors', STUDENT), { username: 'cee', campus: 'goa', points: 0 }));
    await assertFails(applyWith(as(STUDENT), STUDENT, { username: null, claim: null }));
  });
  test('a 21-character username fails the whole batch', async () => {
    const u = 'a'.repeat(21);
    await assertFails(applyWith(as(STUDENT), STUDENT, { username: u, claim: u }));
  });
});

describe('listing a whole campus', () => {
  const seedRequests = () => seed(async (db) => {
    for (const [c, d, e] of [['goa', 'ELEC', STUDENT], ['goa', 'CS', 'f20230900@goa.bits-pilani.ac.in'], ['hyderabad', 'ELEC', OTHER]]) {
      await setDoc(doc(db, 'contributorRequests', `${c}|${d}|${e}`), {
        name: name(e), email: e, campus: c, dept: d, status: 'pending', createdAt: new Date(),
      });
    }
  });
  const campusQ = (db, c, d) => getDocs(query(collection(db, 'contributorRequests'),
    where('campus', '==', c), ...(d ? [where('dept', '==', d)] : []), where('status', '==', 'pending')));

  test('owner and admins list a campus without naming a department', async () => {
    await seedRequests();
    await assertSucceeds(campusQ(as(OWNER), 'goa'));
    await assertSucceeds(campusQ(as(ADMIN), 'goa'));
    await assertSucceeds(campusQ(as(ADMIN_GOA), 'goa'));
    await assertSucceeds(campusQ(as(ADMIN_GOA), 'hyderabad'));
  });
  test('presidents need the department; a student cannot', async () => {
    await seedRequests();
    await assertFails(campusQ(as(PRES), 'goa'));
    await assertSucceeds(campusQ(as(PRES), 'goa', 'ELEC'));
    await assertFails(campusQ(as(PRES), 'goa', 'CS'));
    await assertFails(campusQ(as(PRES), 'hyderabad', 'ELEC'));
    await assertFails(campusQ(as(STUDENT), 'goa'));
    await assertFails(campusQ(as(STUDENT), 'goa', 'ELEC'));
  });
  test('a hyderabad president cannot list goa', async () => {
    await seedRequests();
    await seed(async (db) => {
      await setDoc(doc(db, 'people', HYD_PRES), { name: name(HYD_PRES), campus: 'hyderabad', firstSignIn: 1 });
      await setDoc(doc(db, 'grants', `dept|hyderabad|ELEC|${HYD_PRES}`), {
        role: 'dept', campus: 'hyderabad', scope: 'ELEC', email: HYD_PRES, name: name(HYD_PRES),
        active: true, expiresAt: new Date(Date.now() + 100 * 864e5),
      });
    });
    await assertFails(campusQ(as(HYD_PRES), 'goa', 'ELEC'));
    await assertSucceeds(campusQ(as(HYD_PRES), 'hyderabad', 'ELEC'));
  });
  test('a president listing two departments at once (recorded)', async () => {
    await seedRequests();
    let ok = true;
    try {
      await assertSucceeds(getDocs(query(collection(as(PRES), 'contributorRequests'),
        where('campus', '==', 'goa'), where('dept', 'in', ['ELEC', 'CS']), where('status', '==', 'pending'))));
    } catch { ok = false; }
    console.log(`PRES dept-in-[ELEC,CS] list: ${ok ? 'passes' : 'fails'}`);
  });
});
