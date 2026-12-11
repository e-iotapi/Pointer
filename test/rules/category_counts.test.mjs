// QA-23b: categoryCounts holds one int per (degree, course, category); any
// student adds one, nobody reads or deletes from a client.
import { describe, test } from 'node:test';
import { assertFails, assertSucceeds } from '@firebase/rules-unit-testing';
import { deleteDoc, doc, getDoc, increment, setDoc } from 'firebase/firestore';
import { ADMIN, OWNER, STUDENT, anon, as, seed, useEmulator } from './helpers.mjs';

useEmulator();

const ID = 'B3A7|ECON F211|DEL1';
const add = (db, id = ID) => setDoc(doc(db, 'categoryCounts', id), { n: increment(1) }, { merge: true });
const seedAt = (n, id = ID) => seed((db) => setDoc(doc(db, 'categoryCounts', id), { n }));

describe('categoryCounts', () => {
  test('a student adds one: first write, then a second', async () => {
    await assertSucceeds(add(as(STUDENT)));
    await assertSucceeds(add(as(STUDENT)));
  });
  test('wrong amounts and extra fields fail', async () => {
    const db = as(STUDENT);
    await assertFails(setDoc(doc(db, 'categoryCounts', ID), { n: 5 }));
    await seedAt(1);
    await assertFails(setDoc(doc(db, 'categoryCounts', ID), { n: 3 }));
    await seedAt(2);
    await assertFails(setDoc(doc(db, 'categoryCounts', ID), { n: 0 }));
    await assertFails(setDoc(doc(db, 'categoryCounts', 'B3A7|ECON F211|HEL'), { n: 1, who: 'x' }));
    await assertFails(setDoc(doc(db, 'categoryCounts', 'B3A7|ECON F211|HEL'), { n: 1, uid: 'x' }));
  });
  test('a bad id fails', async () => {
    const db = as(STUDENT);
    for (const id of ['B3A7|ECON F211|CDC1', 'B3A7|econ f211|DEL1', 'B3|ECON F211|DEL1', 'B3A7|ECON F211|del1']) {
      await assertFails(add(db, id));
    }
  });
  test('nobody reads or deletes', async () => {
    await seedAt(2);
    for (const who of [STUDENT, ADMIN, OWNER]) {
      await assertFails(getDoc(doc(as(who), 'categoryCounts', ID)));
      await assertFails(deleteDoc(doc(as(who), 'categoryCounts', ID)));
    }
  });
  test('signed out and non-BITS addresses fail', async () => {
    await assertFails(add(anon()));
    await assertFails(add(as('someone@gmail.com')));
  });
});
