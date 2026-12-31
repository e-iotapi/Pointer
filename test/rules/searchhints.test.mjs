// searchHints/{campus}: students on a campus move one pair's relevance by
// +1 or -1 at a time; nobody rewrites the counts.
import { describe, test } from 'node:test';
import { assertFails, assertSucceeds } from '@firebase/rules-unit-testing';
import { doc, getDoc, increment, setDoc } from 'firebase/firestore';
import { FACULTY, OTHER, OWNER, STUDENT, as, seed, useEmulator } from './helpers.mjs';

useEmulator();

const vote = (db, campus, k, t, by = increment(1)) =>
  setDoc(doc(db, 'searchHints', campus), { q: { [k]: { [t]: by } }, k, t }, { merge: true });

describe('searchHints', () => {
  test('a student votes a pair on their campus, +1 or -1 only', async () => {
    await assertSucceeds(vote(as(STUDENT), 'goa', 'pyq', 'previous year questions'));
    await assertSucceeds(vote(as(STUDENT), 'goa', 'pyq', 'previous year questions'));
    await assertSucceeds(vote(as(STUDENT), 'goa', 'pyq', 'notes', increment(-1)));
    await assertSucceeds(vote(as(STUDENT), 'goa', 'pyq', 'notes', increment(-1)));
    await assertFails(vote(as(STUDENT), 'goa', 'pyq', 'previous year questions', increment(5)));
    await assertFails(vote(as(STUDENT), 'goa', 'pyq', 'notes', increment(-2)));
    await assertFails(vote(as(STUDENT), 'goa', 'pyq', 'notes', 9));
    await assertFails(vote(as(OTHER), 'goa', 'pyq', 'notes'));
    await assertFails(vote(as(STUDENT), 'goa', 'PYQ!', 'notes'));
    await assertFails(vote(as(STUDENT), 'goa', 'notes', 'notes'));
  });

  test('a vote names the pair it moves', async () => {
    await assertFails(setDoc(doc(as(STUDENT), 'searchHints', 'goa'),
      { q: { lab: { practical: increment(1) } }, k: 'lab', t: 'tut' }, { merge: true }));
    await assertFails(setDoc(doc(as(STUDENT), 'searchHints', 'goa'),
      { q: { lab: { practical: increment(1), tut: increment(-1) } }, k: 'lab', t: 'tut' },
      { merge: true }));
  });

  test('keys are short lower-case words; counts are whole numbers', async () => {
    const st = as(STUDENT);
    await assertSucceeds(vote(st, 'goa', 'a'.repeat(40), 'b'.repeat(40)));
    await assertFails(vote(st, 'goa', 'a'.repeat(41), 'notes'));
    await assertFails(vote(st, 'goa', 'notes', 'b'.repeat(41)));
    await seed((db) => setDoc(doc(db, 'searchHints', 'goa'), { q: { pyq: { notes: 1.5, tut: 'x' } } }));
    await assertFails(vote(st, 'goa', 'pyq', 'notes'));
    await assertFails(vote(st, 'goa', 'pyq', 'tut', 'y'));
    await assertSucceeds(vote(st, 'goa', 'pyq', 'papers'));
  });

  test('500 queries and 20 pairs each at most; a vote on a full list still counts', async () => {
    const st = as(STUDENT);
    const many = (n, v) => Object.fromEntries(Array.from({ length: n }, (_, i) => [`q${i}`, v]));
    await seed((db) => setDoc(doc(db, 'searchHints', 'goa'), { q: { ...many(499, { a: 1 }), full: many(20, 1) } }));
    await assertSucceeds(vote(st, 'goa', 'q7', 'a'));
    await assertFails(vote(st, 'goa', 'one more', 'a'));
    await assertSucceeds(vote(st, 'goa', 'full', 'q3'));
    await assertFails(vote(st, 'goa', 'full', 'q20'));
  });

  test('students of the campus write them; nobody else does', async () => {
    for (const who of [OTHER, OWNER, FACULTY]) await assertFails(vote(as(who), 'goa', 'pyq', 'notes'));
    await assertFails(vote(as(STUDENT, { verified: false }), 'goa', 'pyq', 'notes'));
  });

  test('a campus reads its own hints', async () => {
    await seed((db) => setDoc(doc(db, 'searchHints', 'goa'), { q: {} }));
    await assertSucceeds(getDoc(doc(as(STUDENT), 'searchHints', 'goa')));
    await assertFails(getDoc(doc(as(OTHER), 'searchHints', 'goa')));
    await assertSucceeds(getDoc(doc(as(OWNER), 'searchHints', 'goa')));
  });
});
