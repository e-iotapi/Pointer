// reports/{id}: a bug report or a course request from Settings (buildReportPayload in
// lib/features/settings/settings_actions.dart). Create only, with the app's fields and sizes.
import { describe, test } from 'node:test';
import { assertFails, assertSucceeds } from '@firebase/rules-unit-testing';
import { addDoc, collection, doc, getDoc, serverTimestamp, setDoc } from 'firebase/firestore';
import { FACULTY, OWNER, STUDENT, as, seed, useEmulator } from './helpers.mjs';

useEmulator();

const payload = (uid, extra = {}) => ({
  uid, email: STUDENT, type: 'Bug', message: 'The calendar is empty', discipline: 'B3A7', batch: 24,
  appVersion: '2.3.1+131', userAgent: 'Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X)', createdAt: serverTimestamp(),
  ...extra,
});
const send = (who, d) => addDoc(collection(as(who), 'reports'), d);

describe('reports', () => {
  test('the app\'s payload passes, for a student and an owner', async () => {
    await assertSucceeds(send(STUDENT, payload(STUDENT)));
    await assertSucceeds(send(OWNER, payload(OWNER, { email: '', type: 'Missing course', discipline: '----' })));
    await assertSucceeds(send(STUDENT, { uid: STUDENT, message: 'short' }));
  });

  test('someone else\'s uid, no message, or a stranger is refused', async () => {
    await assertFails(send(STUDENT, payload(OWNER)));
    await assertFails(send(STUDENT, payload(STUDENT, { message: '' })));
    await assertFails(send(FACULTY, payload(FACULTY)));
  });

  test('other fields, wrong types and long values are refused', async () => {
    const long = (n) => 'x'.repeat(n);
    const bad = [
      { extra: 1 }, { extra: long(900000) }, { message: long(5000) }, { message: 5 }, { email: long(255) }, { type: long(41) },
      { type: { a: 1 } }, { discipline: long(21) }, { batch: long(11) }, { batch: { a: long(9000) } }, { appVersion: long(41) },
      { userAgent: long(1001) }, { userAgent: [long(9000)] }, { createdAt: long(9000) }, { createdAt: new Date(0) },
    ];
    for (const b of bad) await assertFails(send(STUDENT, payload(STUDENT, b)));
  });

  test('nobody reads or edits one', async () => {
    await seed((db) => setDoc(doc(db, 'reports', 'r'), { uid: STUDENT, message: 'x' }));
    await assertFails(getDoc(doc(as(STUDENT), 'reports', 'r')));
    await assertFails(getDoc(doc(as(OWNER), 'reports', 'r')));
    await assertFails(setDoc(doc(as(STUDENT), 'reports', 'r'), payload(STUDENT)));
  });
});
