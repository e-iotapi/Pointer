// firestore.rules for owners, grants, the staff index, the audit log, people
// and config (docs/topics/03_roles_and_rules.md), against the emulator.
//   cd test/rules && npm install && npm test
import { describe, test } from 'node:test';
import { assertFails, assertSucceeds } from '@firebase/rules-unit-testing';
import {
  collection,
  deleteDoc,
  doc,
  getDoc,
  getDocs,
  query,
  serverTimestamp,
  setDoc,
  where,
  writeBatch,
} from 'firebase/firestore';
import {
  ADMIN, FACULTY, NEVER, OTHER, OWNER, PRES, STUDENT,
  CUSTOM, DEFAULT_CAPS, appoint, as, bump, customGrant, customRole, days, grantId, name, seed, seedBuiltin,
  useEmulator,
} from './helpers.mjs';

useEmulator();

describe('people', () => {
  test('a faculty address is refused a read and a write; student and owner pass', async () => {
    const F = 'testfaculty@goa.bits-pilani.ac.in';
    await assertFails(setDoc(doc(as(F), 'people', F), { name: 'Me', campus: 'goa', firstSignIn: 1 }));
    await assertFails(getDoc(doc(as(FACULTY), 'config', 'grantTerms')));
    await assertSucceeds(getDoc(doc(as(STUDENT), 'config', 'grantTerms')));
    await assertSucceeds(getDoc(doc(as(OWNER), 'config', 'grantTerms')));
  });

  test('a user writes only their own entry', async () => {
    await assertSucceeds(setDoc(doc(as(NEVER), 'people', NEVER), { name: 'Me', campus: 'goa', firstSignIn: 1 }));
    await assertFails(setDoc(doc(as(STUDENT), 'people', NEVER), { name: 'Me', campus: 'goa', firstSignIn: 1 }));
    await assertFails(setDoc(doc(as(NEVER), 'people', NEVER), { name: 'Me', campus: 'pilani', firstSignIn: 1 }));
  });

  test('checked by owners, admins and presidents; browsed by owners only', async () => {
    await assertSucceeds(getDoc(doc(as(OWNER), 'config', 'grantTerms')));
    await assertSucceeds(getDoc(doc(as(PRES), 'people', STUDENT)));
    await assertFails(getDoc(doc(as(STUDENT), 'people', OTHER)));
    // Owners list people for site analytics' count(), which rules treat
    // as a listing; nobody else browses.
    await assertSucceeds(getDocs(collection(as(OWNER), 'people')));
    await assertFails(getDocs(collection(as(ADMIN), 'people')));
    await assertFails(getDocs(collection(as(PRES), 'people')));
  });

  test('a president reads people of their own campus only', async () => {
    await assertFails(getDoc(doc(as(PRES), 'people', OTHER)));
    await assertSucceeds(getDoc(doc(as(PRES), 'people', STUDENT)));
  });

  test('a faculty address with a staff entry reads no staff entry and no person', async () => {
    await seed((db) => setDoc(doc(db, 'staff', FACULTY), {
      email: FACULTY, campus: 'goa', admin: false, presidentOf: ['ELEC'], courses: [], owner: false, expiresAt: days(100),
    }));
    await assertFails(getDoc(doc(as(FACULTY), 'staff', STUDENT)));
    await assertFails(getDoc(doc(as(FACULTY), 'people', STUDENT)));
  });
});

describe('grants', () => {
  const cr = { role: 'course', campus: 'goa', scope: 'EEE F211', email: STUDENT };
  const pres = { role: 'dept', campus: 'goa', scope: 'CS', programme: 'A7', email: STUDENT };

  test('a president appoints a CR in their department, with index and audit', async () => {
    await assertSucceeds(appoint(as(PRES), PRES, cr, { courses: ['EEE F211'] }));
    // INSTR is ELEC too.
    await assertSucceeds(
      appoint(as(PRES), PRES, { ...cr, scope: 'INSTR F311' }, { courses: ['EEE F211', 'INSTR F311'] }),
    );
  });

  test('without the audit entry, or the index, or an agreeing index: refused', async () => {
    await assertFails(appoint(as(PRES), PRES, cr, { courses: ['EEE F211'] }, { audit: false }));
    await assertFails(appoint(as(PRES), PRES, cr, null));
    await assertFails(appoint(as(PRES), PRES, cr, { courses: [] }));
    await assertFails(appoint(as(PRES), PRES, cr, { courses: ['EEE F211', 'CS F211'] }));
    await assertFails(appoint(as(PRES), PRES, cr, { courses: ['EEE F211'] }, { auditPath: 'grants/x' }));
  });

  test('a president stays in their department, campus and tier', async () => {
    await assertFails(appoint(as(PRES), PRES, { ...cr, scope: 'CS F211' }, { courses: ['CS F211'] }));
    await assertFails(
      appoint(as(PRES), PRES, { ...cr, campus: 'hyderabad', email: OTHER }, { courses: ['EEE F211'] }),
    );
    await assertFails(appoint(as(PRES), PRES, pres, { presidentOf: ['CS'] }));
  });

  test('only students on the grant\'s campus, who have signed in', async () => {
    await assertFails(appoint(as(PRES), PRES, { ...cr, email: FACULTY }, { courses: ['EEE F211'] }));
    await assertFails(appoint(as(PRES), PRES, { ...cr, email: NEVER }, { courses: ['EEE F211'] }));
    await assertFails(appoint(as(OWNER), OWNER, { ...pres, campus: 'hyderabad' }, { presidentOf: ['CS'] }));
  });

  test('a president appoints a secretary, who cannot appoint another', async () => {
    const S3 = 'f20230777@goa.bits-pilani.ac.in';
    await seed((db) => setDoc(doc(db, 'people', S3), { name: name(S3), campus: 'goa', firstSignIn: 1 }));
    const sec = { role: 'dept', campus: 'goa', scope: 'ELEC', programme: 'A3', email: STUDENT, secretary: true };
    // The secretary serves the president's own branch, A3.
    await assertFails(appoint(as(PRES), PRES, { ...sec, programme: 'A8' }, { presidentOf: ['ELEC'] }));
    await assertFails(appoint(as(PRES), PRES, { ...sec, programme: null }, { presidentOf: ['ELEC'] }));
    await assertFails(appoint(as(PRES), PRES, { ...sec, scope: 'CS' }, { presidentOf: ['CS'] }));
    await assertSucceeds(appoint(as(PRES), PRES, sec, { presidentOf: ['ELEC'] }));
    // The secretary appoints CRs like a president, never a secretary.
    const cr = { role: 'course', campus: 'goa', scope: 'EEE F211', email: S3 };
    await assertSucceeds(appoint(as(STUDENT), STUDENT, cr, { courses: ['EEE F211'] }));
    await assertFails(appoint(as(STUDENT), STUDENT, { ...sec, email: S3 }, { presidentOf: ['ELEC'] }));
  });

  test('admins appoint presidents; only owners appoint admins', async () => {
    await assertSucceeds(appoint(as(ADMIN), ADMIN, pres, { presidentOf: ['CS'] }));
    const admin = { role: 'admin', campus: 'all', scope: 'all', email: STUDENT };
    await assertFails(appoint(as(ADMIN), ADMIN, admin, { admin: true }));
    await assertSucceeds(appoint(as(OWNER), OWNER, admin, { admin: true }));
  });

  // A fresh project (production, 2026-10-05) had no config/grantTerms and
  // every appointment was refused.
  test('with no grant terms saved, the default terms apply', async () => {
    await seed((db) => deleteDoc(doc(db, 'config', 'grantTerms')));
    const admin = { role: 'admin', campus: 'all', scope: 'all', email: STUDENT };
    await assertSucceeds(appoint(as(OWNER), OWNER, admin, { admin: true }));
  });

  test('a staff entry takes the grant\'s campus and expiry, and keeps the later expiry', async () => {
    await assertFails(appoint(as(PRES), PRES, cr, { courses: ['EEE F211'], expiresAt: days(36500) }));
    await assertFails(appoint(as(PRES), PRES, cr, { courses: ['EEE F211'], campus: 'hyderabad' }));
    await assertSucceeds(appoint(as(PRES), PRES, cr, { courses: ['EEE F211'] }));
    const first = (await getDoc(doc(as(OWNER), 'staff', STUDENT))).data().expiresAt;
    // A second grant that ends sooner: the entry keeps its later expiry.
    const cr2 = { ...cr, scope: 'INSTR F311', expiresAt: days(50) };
    await assertSucceeds(appoint(as(PRES), PRES, cr2, { courses: ['EEE F211', 'INSTR F311'], expiresAt: first }));
    // Revoking one of the two leaves the expiry alone.
    const db = as(PRES);
    const b = writeBatch(db);
    const a = doc(collection(db, 'audit'));
    b.update(doc(db, 'grants', grantId(cr2)), { active: false, auditId: a.id });
    bump(b, db, 'goa', 'grants');
    b.update(doc(db, 'staff', STUDENT), { courses: ['EEE F211'], lastGrant: grantId(cr2) });
    b.set(a, {
      actor: { email: PRES, name: name(PRES), role: 'x' }, action: 'revoke',
      path: `grants/${grantId(cr2)}`, campus: 'goa', at: serverTimestamp(),
    });
    await assertSucceeds(b.commit());
  });

  test('a grant cannot outlast its term', async () => {
    const db = as(PRES);
    const id = grantId(cr);
    const b = writeBatch(db);
    const a = doc(collection(db, 'audit'));
    const exp = days(200); // the staff entry carries the grant's own expiry
    b.set(doc(db, 'grants', id), {
      ...cr, name: name(STUDENT), active: true, expiresAt: exp,
      grantedBy: { email: PRES }, grantedAt: serverTimestamp(), auditId: a.id,
    });
    b.set(doc(db, 'staff', STUDENT), {
      email: STUDENT, campus: 'goa', owner: false, admin: false, presidentOf: [], courses: ['EEE F211'],
      expiresAt: exp, lastGrant: id,
    });
    b.set(a, {
      actor: { email: PRES, name: name(PRES), role: 'president' }, action: 'grant',
      path: `grants/${id}`, campus: 'goa', at: serverTimestamp(),
    });
    await assertFails(b.commit());
  });

  test('an expired president can no longer appoint', async () => {
    await seed((db) => setDoc(doc(db, 'grants', `dept|goa|ELEC|${PRES}`), { expiresAt: days(-1) }, { merge: true }));
    await assertFails(appoint(as(PRES), PRES, cr, { courses: ['EEE F211'] }));
  });

  test('a president revokes a CR, and cannot revoke a president', async () => {
    await appoint(as(PRES), PRES, cr, { courses: ['EEE F211'] });
    const revoke = (db, actor, g, staff) => {
      const id = grantId(g);
      const b = writeBatch(db);
      const a = doc(collection(db, 'audit'));
      b.update(doc(db, 'grants', id), { active: false, auditId: a.id });
      bump(b, db, g.campus, 'grants');
      b.update(doc(db, 'staff', g.email), { ...staff, lastGrant: id });
      b.set(a, {
        actor: { email: actor, name: name(actor), role: 'x' }, action: 'revoke',
        path: `grants/${id}`, campus: g.campus, at: serverTimestamp(),
      });
      return b.commit();
    };
    await assertFails(revoke(as(PRES), PRES, cr, { courses: ['EEE F211'] }));
    await assertSucceeds(revoke(as(PRES), PRES, cr, { courses: [] }));
    const self = { role: 'dept', campus: 'goa', scope: 'ELEC', email: PRES };
    await assertFails(revoke(as(PRES), PRES, self, { presidentOf: [] }));
    await assertSucceeds(revoke(as(ADMIN), ADMIN, self, { presidentOf: [] }));
  });

  test('renewing a president from before branches were kept records one', async () => {
    const id = `dept|goa|CS|${STUDENT}`;
    await seed((db) => setDoc(doc(db, 'grants', id), {
      role: 'dept', campus: 'goa', scope: 'CS', email: STUDENT, name: name(STUDENT),
      active: false, expiresAt: days(-5),
    }));
    const renew = (extra) => {
      const db = as(ADMIN);
      const b = writeBatch(db);
      const a = doc(collection(db, 'audit'));
      const exp = days(100); // the staff entry carries the grant's own expiry
      b.update(doc(db, 'grants', id), { active: true, expiresAt: exp, auditId: a.id, ...extra });
      bump(b, db, 'goa', 'grants');
      b.set(doc(db, 'staff', STUDENT), {
        name: name(STUDENT), email: STUDENT, campus: 'goa', owner: false, admin: false,
        presidentOf: ['CS'], courses: [], expiresAt: exp, lastGrant: id,
      });
      b.set(a, {
        actor: { email: ADMIN, name: name(ADMIN), role: 'x' }, action: 'renew',
        path: `grants/${id}`, campus: 'goa', at: serverTimestamp(),
      });
      return b.commit();
    };
    await assertFails(renew({}));
    await assertSucceeds(renew({ programme: 'A7' }));
  });

  // RoleStore.appoint() first get()s the grant doc to tell a fresh
  // appointment from a renewal; that doc does not exist yet for a first
  // appointment. A get() on a not-yet-existing grant must not error
  // (BUG-02/BUG-49: readsRoster() used to dereference resource.data
  // unconditionally, so any non-owner/admin appointer's pre-read failed).
  test('a get() on a not-yet-existing grant does not error', async () => {
    const id = `course|goa|EEE F211|${STUDENT}`;
    await assertSucceeds(getDoc(doc(as(PRES), 'grants', id)));
    await assertSucceeds(getDoc(doc(as(ADMIN), 'grants', id)));
    // Nothing to leak when there is no document: any mayUse() reader may
    // see that it is absent.
    await assertSucceeds(getDoc(doc(as(OTHER), 'grants', id)));
  });

  test('nobody writes their own staff index to look like a president', async () => {
    await assertFails(
      setDoc(doc(as(STUDENT), 'staff', STUDENT), {
        email: STUDENT, campus: 'goa', presidentOf: ['ELEC'], courses: [], admin: false, owner: false,
        expiresAt: days(10), lastGrant: `dept|goa|ELEC|${PRES}`,
      }),
    );
  });
});

describe('the roster and the audit log', () => {
  test('presidents read their campus; students and other campuses do not', async () => {
    await appoint(as(PRES), PRES, { role: 'course', campus: 'goa', scope: 'EEE F211', email: STUDENT }, { courses: ['EEE F211'] });
    const goa = (db) => query(collection(db, 'grants'), where('campus', '==', 'goa'));
    await assertSucceeds(getDocs(goa(as(PRES))));
    await assertSucceeds(getDocs(goa(as(ADMIN))));
    await assertFails(getDocs(goa(as(STUDENT))));
    await assertFails(getDocs(goa(as(OTHER))));
    const hyd = query(collection(as(PRES), 'grants'), where('campus', '==', 'hyderabad'));
    await assertFails(getDocs(hyd));
    const mine = query(collection(as(STUDENT), 'grants'), where('email', '==', STUDENT));
    await assertSucceeds(getDocs(mine));
    await assertSucceeds(getDocs(query(collection(as(PRES), 'audit'), where('campus', '==', 'goa'))));
    await assertFails(getDocs(query(collection(as(STUDENT), 'audit'), where('campus', '==', 'goa'))));
  });

  test('a president grant on a faculty address, or on another campus, reads no roster (BRK-002/009)', async () => {
    const X = 'f20230777@hyderabad.bits-pilani.ac.in';
    await seed(async (db) => {
      for (const e of [FACULTY, X]) {
        await setDoc(doc(db, 'grants', `dept|goa|ELEC|${e}`), {
          role: 'dept', campus: 'goa', scope: 'ELEC', programme: 'A3', email: e, name: 'P',
          active: true, expiresAt: days(100),
        });
        await setDoc(doc(db, 'staff', e), {
          email: e, campus: 'goa', admin: false, presidentOf: ['ELEC'], courses: [], owner: false, expiresAt: days(100),
        });
      }
    });
    for (const e of [FACULTY, X]) {
      await assertFails(getDocs(query(collection(as(e), 'grants'), where('campus', '==', 'goa'))));
      await assertFails(getDocs(query(collection(as(e), 'audit'), where('campus', '==', 'goa'))));
    }
  });

  test('audit entries cannot be forged or orphaned', async () => {
    const db = as(PRES);
    await assertFails(
      setDoc(doc(db, 'audit', 'x'), {
        actor: { email: OWNER, name: name(OWNER) }, action: 'x', path: 'config/public', campus: 'goa', at: serverTimestamp(),
      }),
    );
    await assertFails(
      setDoc(doc(db, 'audit', 'y'), {
        actor: { email: PRES, name: name(PRES) }, action: 'x', path: 'config/public', campus: 'goa', at: serverTimestamp(),
      }),
    );
  });
});

describe('owners', () => {
  const addOwner = (db, actor, email, data) => {
    const b = writeBatch(db);
    const a = doc(collection(db, 'audit'));
    b.set(doc(db, 'owners', email), { auditId: a.id, ...data });
    bump(b, db, 'goa', 'owners');
    b.set(a, {
      actor: { email: actor, name: name(actor), role: 'owner' }, action: 'owner',
      path: `owners/${email}`, campus: 'all', at: serverTimestamp(),
    });
    return b.commit();
  };

  test('an owner adds an owner; nobody else can', async () => {
    const data = { email: 'two@gmail.com', name: 'Two', active: true, addedBy: { email: OWNER, name: name(OWNER) }, addedAt: serverTimestamp() };
    await assertSucceeds(addOwner(as(OWNER), OWNER, 'two@gmail.com', data));
    await assertFails(addOwner(as(ADMIN), ADMIN, 'three@gmail.com', { ...data, email: 'three@gmail.com', addedBy: { email: ADMIN } }));
  });

  test('the roster lists owners for presidents and admins, not students', async () => {
    for (const who of [OWNER, ADMIN, PRES]) {
      await assertSucceeds(getDocs(collection(as(who), 'owners')));
    }
    await assertFails(getDocs(collection(as(STUDENT), 'owners')));
  });

  test('an owner never deactivates themselves', async () => {
    const off = (db, actor, email) => {
      const b = writeBatch(db);
      const a = doc(collection(db, 'audit'));
      b.update(doc(db, 'owners', email), { active: false, auditId: a.id });
      bump(b, db, 'goa', 'owners');
      b.set(a, {
        actor: { email: actor, name: name(actor), role: 'owner' }, action: 'owner',
        path: `owners/${email}`, campus: 'all', at: serverTimestamp(),
      });
      return b.commit();
    };
    await assertFails(off(as(OWNER), OWNER, OWNER));
    await seed((db) => setDoc(doc(db, 'owners', 'two@gmail.com'), { email: 'two@gmail.com', active: true }));
    await assertSucceeds(off(as(OWNER), OWNER, 'two@gmail.com'));
  });
});

describe('config', () => {
  const write = (db, actor, id, data) => {
    const b = writeBatch(db);
    const a = doc(collection(db, 'audit'));
    b.set(doc(db, 'config', id), { ...data, auditId: a.id });
    if (id === 'grantTerms') bump(b, db, 'goa', 'terms');
    b.set(a, {
      actor: { email: actor, name: name(actor), role: 'x' }, action: 'config',
      path: `config/${id}`, campus: 'all', at: serverTimestamp(),
    });
    return b.commit();
  };

  test('admins change CR and president terms, not the admin term', async () => {
    await assertSucceeds(write(as(ADMIN), ADMIN, 'grantTerms', { crDays: 150, presidentDays: 365, adminDays: 730 }));
    await assertFails(write(as(ADMIN), ADMIN, 'grantTerms', { crDays: 150, presidentDays: 365, adminDays: 900 }));
    await assertSucceeds(write(as(OWNER), OWNER, 'grantTerms', { crDays: 150, presidentDays: 365, adminDays: 900 }));
    await assertFails(write(as(PRES), PRES, 'grantTerms', { crDays: 150, presidentDays: 365, adminDays: 730 }));
  });

  test('public contact: owners and admins', async () => {
    const c = { contactName: 'S', contactMethod: 'whatsapp', contactTarget: '+91', contactEnabled: true };
    await assertSucceeds(write(as(ADMIN), ADMIN, 'public', c));
    await assertFails(write(as(PRES), PRES, 'public', c));
    await assertSucceeds(getDoc(doc(as(STUDENT), 'config', 'public')));
  });
});

describe('one appointment rule', () => {
  const cr = { role: 'course', campus: 'goa', scope: 'EEE F211', email: STUDENT };
  const pres = { role: 'dept', campus: 'goa', scope: 'CS', programme: 'A7', email: STUDENT };

  test('a president still appoints a CR; an admin still appoints a president', async () => {
    await seedBuiltin();
    await assertSucceeds(appoint(as(PRES), PRES, cr, { courses: ['EEE F211'] }));
    const S3 = 'f20230777@goa.bits-pilani.ac.in';
    await seed((db) => setDoc(doc(db, 'people', S3), { name: name(S3), campus: 'goa', firstSignIn: 1 }));
    await assertSucceeds(appoint(as(ADMIN), ADMIN, { ...pres, email: S3 }, { presidentOf: ['CS'] }));
  });

  test('a president cannot appoint a CR once cr has a row president lacks', async () => {
    await seedBuiltin({ cr: [...DEFAULT_CAPS.cr, 'publish'] });
    await assertFails(appoint(as(PRES), PRES, cr, { courses: ['EEE F211'] }));
    await assertFails(appoint(as(ADMIN), ADMIN, cr, { courses: ['EEE F211'] }));
    await assertSucceeds(appoint(as(OWNER), OWNER, cr, { courses: ['EEE F211'] }));
  });

  test('an admin without the appoint row appoints no president', async () => {
    await seedBuiltin({ admin: DEFAULT_CAPS.admin.filter((c) => c !== 'appointPresidents') });
    await assertFails(appoint(as(ADMIN), ADMIN, pres, { presidentOf: ['CS'] }));
  });

  test('an admin with appointAdmins appoints an admin', async () => {
    const admin = { role: 'admin', campus: 'all', scope: 'all', email: STUDENT };
    await assertFails(appoint(as(ADMIN), ADMIN, admin, { admin: true }));
    await seedBuiltin({ admin: [...DEFAULT_CAPS.admin, 'appointAdmins'] });
    await assertSucceeds(appoint(as(ADMIN), ADMIN, admin, { admin: true }));
  });

  // The stable app writes terms to config/grantTerms until B12.
  test('the older config/grantTerms term still bounds a grant', async () => {
    const mk = (n) => {
      const db = as(ADMIN);
      const id = grantId(pres);
      const b = writeBatch(db);
      const a = doc(collection(db, 'audit'));
      const exp = days(n);
      b.set(doc(db, 'grants', id), {
        ...pres, name: name(STUDENT), active: true, expiresAt: exp,
        grantedBy: { email: ADMIN, name: name(ADMIN) }, grantedAt: serverTimestamp(), auditId: a.id,
      });
      b.set(doc(db, 'staff', STUDENT), {
        email: STUDENT, campus: 'goa', owner: false, admin: false, presidentOf: ['CS'], courses: [],
        expiresAt: exp, lastGrant: id,
      });
      b.set(a, {
        actor: { email: ADMIN, name: name(ADMIN), role: 'admin' }, action: 'grant',
        path: `grants/${id}`, campus: 'goa', at: serverTimestamp(),
      });
      bump(b, db, 'goa', 'grants');
      return b.commit();
    };
    await assertFails(mk(380));
    await seed((db) => setDoc(doc(db, 'config', 'grantTerms'), { crDays: 183, presidentDays: 400, adminDays: 730 }));
    await assertSucceeds(mk(380));
  });
});

describe('the staff index reach list', () => {
  const cr = { role: 'course', campus: 'goa', scope: 'EEE F211', email: STUDENT };
  const crReach = { role: 'cr', campus: 'goa', course: 'EEE F211' };

  test('a staff write without reach is still accepted (old build shape)', async () => {
    await assertSucceeds(appoint(as(PRES), PRES, cr, { courses: ['EEE F211'] }));
  });

  test('a staff write with its own reach entry is accepted', async () => {
    await assertSucceeds(appoint(as(PRES), PRES, cr, { courses: ['EEE F211'], reach: [crReach] }));
  });

  test('reach cannot carry an entry the grant does not give', async () => {
    const forged = (reach) => appoint(as(PRES), PRES, cr, { courses: ['EEE F211'], reach });
    await assertFails(forged([crReach, { role: 'admin', campus: 'all' }]));
    await assertFails(forged([{ role: 'cr', campus: 'goa', course: 'CS F211' }]));
    await assertFails(forged([{ role: 'president', campus: 'goa', dept: 'ELEC' }]));
  });

  test('a custom holder with readAuditAndRoster at goa|all lists the Goa roster', async () => {
    await customRole('ro', ['readAuditAndRoster'], 365, 'goa', 'all');
    await customGrant(CUSTOM, 'ro');
    const q = (c) => getDocs(query(collection(as(CUSTOM), 'grants'), where('campus', '==', c)));
    await assertSucceeds(q('goa'));
    await assertFails(q('hyderabad'));
  });

  // A custom grant written with its staff index, as the app writes it.
  const grantCustom = (actor, reach, extra = {}) => {
    const db = as(actor);
    const b = writeBatch(db);
    const a = doc(collection(db, 'audit'));
    const id = `custom|${CUSTOM}`;
    const exp = days(30); // the staff entry carries the grant's own expiry
    b.set(doc(db, 'grants', id), {
      role: 'custom', campus: 'goa', scope: 'role', email: CUSTOM, roleId: 'avg', name: name(CUSTOM),
      active: true, expiresAt: exp, grantedBy: { email: actor, name: name(actor) },
      grantedAt: serverTimestamp(), auditId: a.id,
    });
    b.set(doc(db, 'staff', CUSTOM), {
      email: CUSTOM, name: name(CUSTOM), campus: 'goa', owner: false, admin: false, presidentOf: [],
      courses: [], expiresAt: exp, lastGrant: id, reach, ...extra,
    });
    b.set(a, {
      actor: { email: actor, name: name(actor), role: 'test' }, action: 'grant', path: `grants/${id}`,
      campus: 'goa', before: null, after: 'custom', at: serverTimestamp(),
    });
    bump(b, db, 'goa', 'grants');
    return b.commit();
  };

  test('a custom grant writes its index entry from the role scope', async () => {
    await customRole('avg', ['averages'], 365, 'goa', 'ELEC');
    await seed((db) => setDoc(doc(db, 'people', CUSTOM), { name: name(CUSTOM), campus: 'goa', firstSignIn: 1 }));
    await assertSucceeds(grantCustom(ADMIN, [{ role: 'custom', campus: 'goa', dept: 'ELEC' }]));
  });

  test('a custom grant cannot write a wider index entry', async () => {
    await customRole('avg', ['averages'], 365, 'goa', 'ELEC');
    await seed((db) => setDoc(doc(db, 'people', CUSTOM), { name: name(CUSTOM), campus: 'goa', firstSignIn: 1 }));
    await assertFails(grantCustom(ADMIN, [{ role: 'custom', campus: 'all', dept: 'all' }]));
    await assertFails(grantCustom(ADMIN, [{ role: 'admin', campus: 'all' }]));
    await assertFails(grantCustom(ADMIN, [{ role: 'custom', campus: 'goa', dept: 'ELEC' }], { admin: true }));
  });
});
