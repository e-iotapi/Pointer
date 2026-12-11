// Dubai is out of the rules (8b-3, R2): its addresses and campus are refused.
// Nothing is deleted from Firestore; the old documents stay, unreachable.
import { describe, test } from 'node:test';
import { assertFails, assertSucceeds } from '@firebase/rules-unit-testing';
import { doc, getDoc, setDoc } from 'firebase/firestore';
import { OWNER, STUDENT, as, name, seed, useEmulator } from './helpers.mjs';

useEmulator();

const DUBAI = 'f20230901@dubai.bits-pilani.ac.in';
const DUBAI_OWNER = 'rao@dubai.bits-pilani.ac.in';
const person = (campus) => ({ name: 'N', campus, firstSignIn: 1 });

describe('a Dubai address is refused', () => {
  test('users doc, heads, people create', async () => {
    const db = as(DUBAI);
    await assertFails(getDoc(doc(db, 'users', DUBAI)));
    await assertFails(getDoc(doc(db, 'heads', 'goa')));
    await assertFails(setDoc(doc(db, 'people', DUBAI), person('dubai')));
    await assertFails(setDoc(doc(db, 'people', DUBAI), person('goa')));
  });
  test('the goa student still passes', async () => {
    const db = as(STUDENT);
    await assertSucceeds(getDoc(doc(db, 'heads', 'goa')));
    await assertSucceeds(setDoc(doc(db, 'people', STUDENT), person('goa')));
  });
  test('the other campuses still pass', async () => {
    for (const c of ['hyderabad', 'pilani']) {
      const e = `f20230777@${c}.bits-pilani.ac.in`;
      await assertSucceeds(setDoc(doc(as(e), 'people', e), person(c)));
    }
  });
});

describe('a Dubai-domain owner', () => {
  test('is still an owner through owners/{email}, but cannot take campus dubai', async () => {
    await seed((db) => setDoc(doc(db, 'owners', DUBAI_OWNER), { email: DUBAI_OWNER, name: name(DUBAI_OWNER), active: true }));
    const db = as(DUBAI_OWNER);
    await assertSucceeds(getDoc(doc(db, 'owners', DUBAI_OWNER)));
    await assertFails(setDoc(doc(as(OWNER), 'people', OWNER), person('dubai')));
  });
});
