// firestore.rules for signInLog: nobody adds entries (failed sign-ins go to
// /api/signin-log); only owners read the old ones.
import { describe, test } from 'node:test';
import { assertFails, assertSucceeds } from '@firebase/rules-unit-testing';
import { addDoc, collection, deleteDoc, doc, getDocs, serverTimestamp, setDoc, updateDoc } from 'firebase/firestore';
import { OWNER, STUDENT, anon, as, seed, useEmulator } from './helpers.mjs';

useEmulator();

const entry = () => ({
  outcome: 'failed', stage: 'popup', code: 'popup-closed-by-user', message: 'Firebase: Error.',
  attempt: 1, ms: 12000, ua: 'Mozilla/5.0', device: 'android', browser: 'chrome',
  standalone: false, path: '/calculator/', at: serverTimestamp(),
});

describe('signInLog', () => {
  test('nobody adds an entry, even of the old exact shape', async () => {
    for (const db of [anon(), as(STUDENT), as(OWNER)]) {
      await assertFails(addDoc(collection(db, 'signInLog'), entry()));
    }
  });

  test('only owners read; nobody edits', async () => {
    await seed((db) => setDoc(doc(db, 'signInLog', 'x'), { outcome: 'failed' }));
    await assertFails(getDocs(collection(anon(), 'signInLog')));
    await assertFails(getDocs(collection(as(STUDENT), 'signInLog')));
    await assertSucceeds(getDocs(collection(as(OWNER), 'signInLog')));
    const ref = doc(as(OWNER), 'signInLog/x');
    await assertFails(updateDoc(ref, { outcome: 'ok' }));
    await assertFails(deleteDoc(ref));
  });
});
