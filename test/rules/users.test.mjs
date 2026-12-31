// users/{uid}: the sync document (docs/topics/04_quota_and_perf.md). A push is a plain
// update the rules accept only as rev + 1; a pull check is a one-document
// query that returns nothing when the server copy has not moved.
import { describe, test } from 'node:test';
import assert from 'node:assert/strict';
import { assertFails, assertSucceeds } from '@firebase/rules-unit-testing';
import {
  collection, deleteField, doc, getDoc, getDocs, query, serverTimestamp, setDoc, updateDoc, where,
} from 'firebase/firestore';
import { STUDENT, OTHER, env, seed as seedAdmin, useEmulator } from './helpers.mjs';

useEmulator();

const me = () =>
  env.authenticatedContext('uid-student', { email: STUDENT, email_verified: true }).firestore();
const other = () =>
  env.authenticatedContext('uid-other', { email: OTHER, email_verified: true }).firestore();

/// A later push the way the app writes it, after its wait: the stored stamp is
/// moved back first, so the 2 s between pushes has passed.
const T = serverTimestamp;
const past = (uid = 'uid-student', ms = 5000) =>
  seedAdmin((db) => updateDoc(doc(db, 'users', uid), { updatedAt: new Date(Date.now() - ms) }));
const push = async (ref, data) => {
  await past();
  return updateDoc(ref, { updatedAt: T(), ...data });
};

describe('users', () => {
  test('the first push creates the doc; later pushes move rev by exactly one', async () => {
    const ref = doc(me(), 'users/uid-student');
    await assertSucceeds(setDoc(ref, { rev: 1, data: '{}', uid: 'uid-student' }));
    await assertSucceeds(push(ref, { rev: 2, data: '{"a":1}' }));
    await assertFails(push(ref, { rev: 2, data: '{"a":2}' }));
    await assertFails(push(ref, { rev: 5, data: '{"a":3}' }));
    await assertFails(push(ref, { rev: 3, uid: 'uid-other' }));
  });

  test('the pull check sees only a newer copy of its own doc', async () => {
    await assertSucceeds(setDoc(doc(me(), 'users/uid-student'), { rev: 1, data: '{}', uid: 'uid-student' }));
    const mine = (rev) => query(
      collection(me(), 'users'),
      where('uid', '==', 'uid-student'),
      where('rev', '>', rev),
    );
    assert.equal((await assertSucceeds(getDocs(mine(1)))).size, 0);
    assert.equal((await assertSucceeds(getDocs(mine(0)))).size, 1);
    await assertFails(getDocs(query(
      collection(other(), 'users'),
      where('uid', '==', 'uid-student'),
      where('rev', '>', 0),
    )));
  });
  // C5a: screen scores ride on the normal push as a `use` map; no rules key list.
  test('a normal push may carry a use map (create and update); the rev rule still holds', async () => {
    const ref = doc(me(), 'users/uid-student');
    const use = { marks: 120, calendar: 40, at: 20800 };
    await assertSucceeds(setDoc(ref, { rev: 1, data: '{}', uid: 'uid-student', use }));
    await assertSucceeds(push(ref, { rev: 2, data: '{"a":1}', use: { ...use, marks: 130 } }));
    await assertFails(push(ref, { rev: 2, data: '{"a":2}', use }));
    await assertFails(updateDoc(ref, { use })); // use alone, no rev/data: not allowed
  });

  // C5b: `use` is checked when present; absent stays valid (the stable app).
  describe('use', () => {
    const ref = () => doc(me(), 'users/uid-student');
    const base = { data: '{}', uid: 'uid-student' };
    const seed = () => assertSucceeds(setDoc(ref(), { rev: 1, ...base }));

    test('a stable-shaped push (no use) still works, create and update', async () => {
      await seed();
      await assertSucceeds(push(ref(), { rev: 2, data: '{"gpa":8}' }));
    });
    test('a valid use passes, including an empty-ish one with only at', async () => {
      await seed();
      await assertSucceeds(push(ref(), { rev: 2, data: '{}', use: { marks: 1, tour: 100000, at: 20800 } }));
      await assertSucceeds(push(ref(), { rev: 3, data: '{}', use: { at: 20800 } }));
    });
    test('a stored use is not re-checked by a stable-shaped update that leaves it alone', async () => {
      await assertSucceeds(setDoc(ref(), { rev: 1, ...base, use: { marks: 5, at: 1 } }));
      await assertSucceeds(push(ref(), { rev: 2, data: '{}' }));
      await seedAdmin((db) => setDoc(doc(db, 'users/uid-student'), { rev: 10, ...base, use: { gone: 5, at: 'x' } }));
      await assertSucceeds(push(ref(), { rev: 11, data: '{"a":1}' }));
    });
    test('writing an invalid use is still denied, on update and create', async () => {
      await seedAdmin((db) => setDoc(doc(db, 'users/uid-student'), { rev: 10, ...base, use: { gone: 5, at: 'x' } }));
      await assertFails(push(ref(), { rev: 11, data: '{}', use: { gone: 6, at: 'x' } }));
      await assertSucceeds(push(ref(), { rev: 11, data: '{}', use: { marks: 6, at: 1 } }));
      await assertFails(setDoc(doc(other(), 'users/uid-other'), { rev: 1, ...base, uid: 'uid-other', use: { x: 1 } }));
    });
    test('an unknown key, a negative or too-big value, a wrong type or a non-map is refused', async () => {
      await seed();
      const bad = [
        { marks: 1, hacked: 1, at: 1 },
        { marks: -1, at: 1 },
        { marks: 0, at: 1 },
        { marks: 100001, at: 1 },
        { marks: 1.5, at: 1 },
        { marks: '5', at: 1 },
        { marks: 5, at: '1' },
        { marks: 5, at: -1 },
        'marks',
        [1, 2],
      ];
      for (const use of bad) {
        await assertFails(push(ref(), { rev: 2, data: '{}', use }));
      }
      await assertFails(setDoc(doc(me(), 'users/uid-student'), { rev: 1, ...base, use: { x: 1 } }));
    });
  });

  // B1: prefs ride on the sync doc; owner-only, two bool flags, no rev needed.
  describe('prefs', () => {
    const seedDoc = (extra = {}) => assertSucceeds(
      setDoc(doc(me(), 'users/uid-student'), { rev: 1, data: '{}', uid: 'uid-student', ...extra }));

    test('the owner sets the flags with a prefs-only update', async () => {
      await seedDoc();
      const ref = doc(me(), 'users/uid-student');
      await assertSucceeds(updateDoc(ref, { 'prefs.offshootHidden': true }));
      await assertSucceeds(updateDoc(ref, { 'prefs.tourSeen': false }));
      await assertSucceeds(updateDoc(ref, { prefs: { offshootHidden: false, tourSeen: true } }));
    });

    test('betaOptIn (QA-25) is a bool, set alone or with the others; a string or another uid is refused', async () => {
      await seedDoc();
      const ref = doc(me(), 'users/uid-student');
      await assertSucceeds(updateDoc(ref, { 'prefs.betaOptIn': true }));
      await assertSucceeds(updateDoc(ref, { prefs: { offshootHidden: true, tourSeen: true, betaOptIn: false } }));
      await assertFails(updateDoc(ref, { 'prefs.betaOptIn': 'beta' }));
      await assertFails(updateDoc(ref, { 'prefs.channel': 'beta' }));
      await assertFails(updateDoc(doc(other(), 'users/uid-student'), { 'prefs.betaOptIn': true }));
    });

    test('another uid cannot write them', async () => {
      await seedDoc();
      await assertFails(updateDoc(doc(other(), 'users/uid-student'), { 'prefs.offshootHidden': true }));
    });

    test('an unknown key or a non-bool value is refused', async () => {
      await seedDoc();
      const ref = doc(me(), 'users/uid-student');
      await assertFails(updateDoc(ref, { 'prefs.theme': true }));
      await assertFails(updateDoc(ref, { 'prefs.offshootHidden': 'yes' }));
      await assertFails(updateDoc(ref, { prefs: 'x' }));
    });

    test('prefs with data but no rev bump is refused; a rev + 1 push may carry them', async () => {
      await seedDoc();
      const ref = doc(me(), 'users/uid-student');
      await assertFails(updateDoc(ref, { 'prefs.tourSeen': true, data: '{"a":1}' }));
      await assertSucceeds(updateDoc(ref, { 'prefs.tourSeen': true }));
      await assertSucceeds(push(ref, { rev: 2, data: '{"a":1}' }));
      assert.equal((await assertSucceeds(getDoc(ref))).data().prefs.tourSeen, true);
    });

    test('a doc that carries prefs still takes normal pushes and still needs rev + 1', async () => {
      await seedDoc({ prefs: { offshootHidden: true } });
      const ref = doc(me(), 'users/uid-student');
      await assertSucceeds(push(ref, { rev: 2, data: '{"a":1}' }));
      await assertFails(push(ref, { rev: 2, data: '{"a":2}' }));
    });
  });

  // The space between pushes: the app waits 30 s after an edit (syncPushDebounce),
  // the rules ask for 2 s and the server's own time.
  describe('time between pushes', () => {
    const ref = () => doc(me(), 'users/uid-student');
    const stored = (extra) => seedAdmin((db) => setDoc(doc(db, 'users/uid-student'), { rev: 1, data: '{}', uid: 'uid-student', ...extra }));

    test('a push right after another is refused, one after 2 s passes', async () => {
      await assertSucceeds(setDoc(ref(), { rev: 1, data: '{}', uid: 'uid-student', updatedAt: T() }));
      await assertFails(updateDoc(ref(), { rev: 2, data: '{"a":1}', updatedAt: T() }));
      await new Promise((r) => setTimeout(r, 2200));
      await assertSucceeds(updateDoc(ref(), { rev: 2, data: '{"a":1}', updatedAt: T() }));
      await assertFails(updateDoc(ref(), { rev: 3, data: '{"a":2}', updatedAt: T() }));
    });

    test('a push carries the server time: none, another time or no field at all is refused', async () => {
      await stored({ updatedAt: new Date(Date.now() - 60000) });
      await assertFails(updateDoc(ref(), { rev: 2, data: '{"a":1}' }));
      await assertFails(updateDoc(ref(), { rev: 2, data: '{"a":1}', updatedAt: new Date(0) }));
      await assertFails(updateDoc(ref(), { rev: 2, data: '{"a":1}', updatedAt: 5 }));
      await assertFails(updateDoc(ref(), { rev: 2, data: '{"a":1}', updatedAt: deleteField() }));
      await assertSucceeds(updateDoc(ref(), { rev: 2, data: '{"a":1}', updatedAt: T() }));
    });

    test('a document with no stamp, or one that is not a time, takes its first push at once', async () => {
      for (const extra of [{}, { updatedAt: 5 }, { updatedAt: null }]) {
        await stored(extra);
        await assertSucceeds(updateDoc(ref(), { rev: 2, data: '{"a":1}', updatedAt: T() }));
        await assertFails(updateDoc(ref(), { rev: 3, data: '{"a":2}', updatedAt: T() }));
      }
    });

    test('prefs alone do not wait and leave the stamp', async () => {
      await stored({ updatedAt: new Date() });
      await assertSucceeds(updateDoc(ref(), { 'prefs.tourSeen': true }));
      await assertSucceeds(updateDoc(ref(), { 'prefs.tourSeen': false }));
      await assertFails(updateDoc(ref(), { 'prefs.tourSeen': true, updatedAt: T() }));
    });
  });
});
