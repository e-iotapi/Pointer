// QA-24, 8b-13: the built-in admin decides contributor requests on every
// campus; presidents and custom roles stay on their own; "Reject all" batch size.
import assert from 'node:assert/strict';
import { beforeEach, describe, test } from 'node:test';
import { assertFails, assertSucceeds } from '@firebase/rules-unit-testing';
import { Timestamp, collection, doc, getDoc, increment, serverTimestamp, setDoc, writeBatch } from 'firebase/firestore';
import { ADMIN_GOA, CUSTOM, OWNER, PRES, STUDENT, adminGoa, as, customGrant, customRole, days, name, seed, useEmulator } from './helpers.mjs';

useEmulator();
beforeEach(() => adminGoa());

const CAMPUSES = ['goa', 'hyderabad', 'pilani'];
const applicant = (campus, i = 1) => `f2023${String(7000 + i)}@${campus}.bits-pilani.ac.in`;
const rid = (campus, e) => `${campus}|ELEC|${e}`;
const HYD_PRES = 'f20230803@hyderabad.bits-pilani.ac.in';
const HYD_CUSTOM = 'f20231235@hyderabad.bits-pilani.ac.in';
const GOA_CUSTOM = 'f20231234@goa.bits-pilani.ac.in';
const SENTINEL = Timestamp.fromDate(new Date('2100-01-01T00:00:00Z'));

const seedRequests = (campus, n = 1) => seed(async (db) => {
  for (let i = 1; i <= n; i++) {
    const e = applicant(campus, i);
    await setDoc(doc(db, 'people', e), { name: name(e), campus, firstSignIn: 1 });
    await setDoc(doc(db, 'contributors', e), { username: 'u' + campus + i, campus, points: 0 });
    await setDoc(doc(db, 'contributorRequests', rid(campus, e)), {
      name: name(e), email: e, campus, dept: 'ELEC', status: 'pending', createdAt: new Date(),
    });
  }
});

// One batch declining the first n requests of [campus]: update + audit each, one marker bump.
function declineMany(db, actor, campus, n) {
  const b = writeBatch(db);
  for (let i = 1; i <= n; i++) {
    const e = applicant(campus, i);
    const a = doc(collection(db, 'audit'));
    b.set(a, {
      actor: { email: actor, name: name(actor), role: 'test' }, action: 'x',
      path: `contributorRequests/${rid(campus, e)}`, campus, at: serverTimestamp(),
    });
    b.update(doc(db, 'contributorRequests', rid(campus, e)), {
      status: 'declined', decidedBy: actor, decidedAt: serverTimestamp(), reason: 'no', auditId: a.id,
    });
  }
  b.set(doc(db, 'heads', campus), { v: { 'contributorRequests/ELEC': increment(1) } }, { merge: true });
  return b.commit();
}

function approveOne(db, actor, campus) {
  const e = applicant(campus);
  const b = writeBatch(db);
  const audit = (path) => {
    const r = doc(collection(db, 'audit'));
    b.set(r, {
      actor: { email: actor, name: name(actor), role: 'test' }, action: 'x', path, campus, at: serverTimestamp(),
    });
    return r.id;
  };
  const auditId = audit(`contributorRequests/${rid(campus, e)}`);
  b.update(doc(db, 'contributorRequests', rid(campus, e)), {
    status: 'approved', decidedBy: actor, decidedAt: serverTimestamp(), auditId,
  });
  const gid = `contributor|${campus}|${campus}|${e}`;
  b.set(doc(db, 'grants', gid), {
    role: 'contributor', campus, scope: campus, email: e, name: name(e), dept: 'ELEC',
    active: true, expiresAt: SENTINEL, grantedBy: { email: actor, name: name(actor) },
    grantedAt: serverTimestamp(), auditId: audit(`grants/${gid}`),
  });
  b.set(doc(db, 'heads', campus), {
    v: { 'contributorRequests/ELEC': increment(1), grants: increment(1) },
  }, { merge: true });
  return b.commit();
}

describe('the built-in admin decides on every campus', () => {
  for (const c of CAMPUSES) {
    test(`goa admin declines on ${c}`, async () => {
      await seedRequests(c);
      await assertSucceeds(declineMany(as(ADMIN_GOA), ADMIN_GOA, c, 1));
    });
    test(`goa admin approves on ${c}`, async () => {
      await seedRequests(c);
      await assertSucceeds(approveOne(as(ADMIN_GOA), ADMIN_GOA, c));
    });
    test(`owner declines on ${c}`, async () => {
      await seedRequests(c);
      await assertSucceeds(declineMany(as(OWNER), OWNER, c, 1));
    });
  }
  test('a student cannot decide', async () => {
    await seedRequests('goa');
    await assertFails(declineMany(as(STUDENT), STUDENT, 'goa', 1));
  });
});

describe('presidents and custom roles stay on their own campus', () => {
  test('a goa president cannot decide a hyderabad request, but decides on goa', async () => {
    await seedRequests('hyderabad');
    await seedRequests('goa');
    await assertFails(declineMany(as(PRES), PRES, 'hyderabad', 1));
    await assertSucceeds(declineMany(as(PRES), PRES, 'goa', 1));
  });
  test('a hyderabad president cannot decide a goa request', async () => {
    await seed(async (db) => {
      await setDoc(doc(db, 'people', HYD_PRES), { name: name(HYD_PRES), campus: 'hyderabad', firstSignIn: 1 });
      await setDoc(doc(db, 'grants', `dept|hyderabad|ELEC|${HYD_PRES}`), {
        role: 'dept', campus: 'hyderabad', scope: 'ELEC', programme: 'A3', email: HYD_PRES,
        name: name(HYD_PRES), active: true, expiresAt: days(100),
      });
    });
    await seedRequests('goa');
    await assertFails(declineMany(as(HYD_PRES), HYD_PRES, 'goa', 1));
  });
  test('a goa custom role with the row cannot decide a hyderabad request', async () => {
    await customRole('r1', ['approveContributors'], 365, 'all', 'all');
    await customGrant(GOA_CUSTOM, 'r1');
    await seedRequests('hyderabad');
    await seedRequests('goa');
    await assertFails(declineMany(as(GOA_CUSTOM), GOA_CUSTOM, 'hyderabad', 1));
    await assertSucceeds(declineMany(as(GOA_CUSTOM), GOA_CUSTOM, 'goa', 1));
  });
  test('a hyderabad custom role cannot decide a goa request', async () => {
    await customRole('r1', ['approveContributors'], 365, 'all', 'all');
    await customGrant(HYD_CUSTOM, 'r1');
    await seedRequests('goa');
    await assertFails(declineMany(as(HYD_CUSTOM), HYD_CUSTOM, 'goa', 1));
  });
});

// "Reject all": declines per batch. Each document is evaluated on its own, so the
// rules never bite: the limit is Firestore's 500 writes per batch (update + audit each).
describe('MAX_DECLINES_BATCH', () => {
  const cases = [
    ['owner', OWNER, 'hyderabad'],
    ['goa admin on a hyderabad request', ADMIN_GOA, 'hyderabad'],
    ['goa president on goa', PRES, 'goa'],
  ];
  for (const [label, actor, campus] of cases) {
    test(`${label}: find the largest K`, async () => {
      let max = 0;
      // A batch holds 500 writes: 249 declines (update + audit) plus the marker.
      for (const k of [1, 2, 5, 10, 20, 40, 80, 150, 249]) {
        await seedRequests(campus, k);
        let ok = true;
        try { await assertSucceeds(declineMany(as(actor), actor, campus, k)); } catch { ok = false; }
        if (!ok) break;
        max = k;
      }
      assert.equal(max, 249, `${label}: MAX_DECLINES_BATCH`);
    });
  }
});

describe('an everywhere ask fails closed for approveContributors (W0)', () => {
  test('a custom approveContributors role cannot read a contributors doc whose campus is all', async () => {
    await customRole('appr', ['approveContributors'], 365, 'goa', 'all');
    await customGrant(CUSTOM, 'appr');
    await seed((db) => setDoc(doc(db, 'contributors', 'x@y.z'), { campus: 'all', points: 0 }));
    await seed((db) => setDoc(doc(db, 'contributors', 'g@y.z'), { campus: 'goa', points: 0 }));
    await assertFails(getDoc(doc(as(CUSTOM), 'contributors', 'x@y.z')));
    await assertSucceeds(getDoc(doc(as(CUSTOM), 'contributors', 'g@y.z')));
  });
});
