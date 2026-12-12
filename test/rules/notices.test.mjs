// N1: notices/{campus} (broadcast, read through the heads marker `notices`)
// and inbox/{email}/items (a notice for one person, written by the decider).
import { beforeEach, describe, test } from 'node:test';
import { assertFails, assertSucceeds } from '@firebase/rules-unit-testing';
import {
  Timestamp, collection, deleteDoc, doc, getDoc, getDocs, increment, serverTimestamp, setDoc, updateDoc, writeBatch,
} from 'firebase/firestore';
import {
  ADMIN, ADMIN_GOA, OTHER, OWNER, PRES, STUDENT, adminGoa, as, customGrant, customRole, days, name, seed, seedBuiltin, useEmulator,
} from './helpers.mjs';

useEmulator();
beforeEach(() => adminGoa());

const SECRETARY = 'f20230804@goa.bits-pilani.ac.in';
const CR_GOA = 'f20230805@goa.bits-pilani.ac.in';
const EXPIRED_PRES = 'f20230806@goa.bits-pilani.ac.in';
const CUSTOM = 'f20231234@goa.bits-pilani.ac.in';
const APPLICANT = 'f20230777@goa.bits-pilani.ac.in';
const K = 'aaaaaaaa1';

const item = (actor, extra = {}) => ({
  title: 'Hello', body: 'World', dept: 'all', kind: 'news',
  by: { email: actor, name: name(actor) }, at: serverTimestamp(), until: days(30), ...extra,
});

function headBump(b, db, campus) {
  b.set(doc(db, 'heads', campus), { v: { notices: increment(1) } }, { merge: true });
}

function auditFor(b, db, actor, campus, path) {
  const a = doc(collection(db, 'audit'));
  b.set(a, { actor: { email: actor, name: name(actor), role: 'test' }, action: 'x', path, campus, at: serverTimestamp() });
  return a.id;
}

/// Writes notices/{campus} with [items] (the whole map after the change), [k] the one key that moved.
function write(db, actor, campus, items, k, { bump = true, auditPath, extra = {} } = {}) {
  const b = writeBatch(db);
  const auditId = auditFor(b, db, actor, campus, auditPath ?? `notices/${campus}`);
  b.set(doc(db, 'notices', campus), { items, k, auditId, ...extra });
  if (bump) headBump(b, db, campus);
  return b.commit();
}

const post = (db, actor, campus, it, opts) => write(db, actor, campus, { [K]: it }, K, opts);
const seedNotices = (campus, items) => seed((db) => setDoc(doc(db, 'notices', campus), { items, k: 'seed', auditId: 'x' }));
const old = (actor, extra = {}) => ({
  title: 'Old', body: 'x', dept: 'all', by: { email: actor, name: name(actor) }, at: Timestamp.now(), until: days(10), ...extra,
});

describe('who posts', () => {
  test('owner and admin post to all three campuses in one batch', async () => {
    for (const who of [OWNER, ADMIN]) {
      const db = as(who);
      const b = writeBatch(db);
      for (const c of ['goa', 'hyderabad', 'pilani']) await seedNotices(c, {});
      for (const c of ['goa', 'hyderabad', 'pilani']) {
        const auditId = auditFor(b, db, who, c, `notices/${c}`);
        b.set(doc(db, 'notices', c), { items: { [K]: item(who) }, k: K, auditId });
        headBump(b, db, c);
      }
      await assertSucceeds(b.commit());
    }
  });
  test('admin posts all and CS to hyderabad', async () => {
    await assertSucceeds(post(as(ADMIN_GOA), ADMIN_GOA, 'hyderabad', item(ADMIN_GOA)));
    await seedNotices('hyderabad', {});
    await assertSucceeds(post(as(ADMIN_GOA), ADMIN_GOA, 'hyderabad', item(ADMIN_GOA, { dept: 'CS' })));
  });
  test('a president posts to their own department only', async () => {
    await assertSucceeds(post(as(PRES), PRES, 'goa', item(PRES, { dept: 'ELEC' })));
    await seedNotices('goa', {});
    await assertFails(post(as(PRES), PRES, 'goa', item(PRES, { dept: 'all' })));
    await assertFails(post(as(PRES), PRES, 'goa', item(PRES, { dept: 'CS' })));
    await assertFails(post(as(PRES), PRES, 'hyderabad', item(PRES, { dept: 'ELEC' })));
  });
  test('a secretary posts to their department', async () => {
    await seed(async (db) => {
      await setDoc(doc(db, 'people', SECRETARY), { name: name(SECRETARY), campus: 'goa', firstSignIn: 1 });
      await setDoc(doc(db, 'grants', `dept|goa|ELEC|${SECRETARY}`), {
        role: 'dept', campus: 'goa', scope: 'ELEC', email: SECRETARY, name: name(SECRETARY),
        secretary: true, active: true, expiresAt: days(100),
      });
    });
    await assertSucceeds(post(as(SECRETARY), SECRETARY, 'goa', item(SECRETARY, { dept: 'ELEC' })));
  });
  test('students, CRs, custom roles and expired presidents cannot', async () => {
    await seedBuiltin();
    await seed(async (db) => {
      for (const e of [CR_GOA, EXPIRED_PRES]) await setDoc(doc(db, 'people', e), { name: name(e), campus: 'goa', firstSignIn: 1 });
      await setDoc(doc(db, 'grants', `course|goa|CS F111|${CR_GOA}`), {
        role: 'course', campus: 'goa', scope: 'CS F111', email: CR_GOA, name: name(CR_GOA), active: true, expiresAt: days(100),
      });
      await setDoc(doc(db, 'grants', `dept|goa|ELEC|${EXPIRED_PRES}`), {
        role: 'dept', campus: 'goa', scope: 'ELEC', email: EXPIRED_PRES, name: name(EXPIRED_PRES), active: true, expiresAt: days(-1),
      });
    });
    await customRole('all-rows', ['approveContributors', 'claimElectives', 'reviewGateSwitch', 'publishTimetable', 'publishDirectly', 'contribute']);
    await customGrant(CUSTOM, 'all-rows');
    for (const who of [STUDENT, CR_GOA, CUSTOM, EXPIRED_PRES]) {
      await assertFails(post(as(who), who, 'goa', item(who, { dept: 'ELEC' })));
      await assertFails(post(as(who), who, 'goa', item(who)));
    }
  });
});

describe('custom roles post within their own campus', () => {
  const setup = async (noticeDepts, caps = ['postNotices']) => {
    await customRole('poster', caps, 365, 'all', 'all', noticeDepts === undefined ? {} : { noticeDepts });
    await customGrant(CUSTOM, 'poster');
  };
  const tryPost = async (campus, dept) => {
    await seedNotices(campus, {});
    return post(as(CUSTOM), CUSTOM, campus, item(CUSTOM, { dept }));
  };
  test('reach "all": the whole campus and any department, own campus only', async () => {
    await setup(['all']);
    await assertSucceeds(tryPost('goa', 'all'));
    await assertSucceeds(tryPost('goa', 'CS'));
    await assertFails(tryPost('hyderabad', 'all'));
    await assertFails(tryPost('hyderabad', 'CS'));
  });
  test('reach by departments: only those', async () => {
    await setup(['ELEC', 'CS']);
    await assertSucceeds(tryPost('goa', 'ELEC'));
    await assertSucceeds(tryPost('goa', 'CS'));
    await assertFails(tryPost('goa', 'ME'));
    await assertFails(tryPost('goa', 'all'));
    await assertFails(tryPost('hyderabad', 'ELEC'));
  });
  test('no reach field, an empty reach, or no postNotices row: refused', async () => {
    await setup(undefined);
    await assertFails(tryPost('goa', 'ELEC'));
    await customRole('poster', ['postNotices'], 365, 'all', 'all', { noticeDepts: [] });
    await assertFails(tryPost('goa', 'ELEC'));
    await customRole('poster', ['contribute'], 365, 'all', 'all', { noticeDepts: ['all'] });
    await assertFails(tryPost('goa', 'ELEC'));
  });
  test('the role doc: noticeDepts must be a list of known departments (owner writes)', async () => {
    const db = as(OWNER);
    const role = (extra) => {
      const b = writeBatch(db);
      const auditId = auditFor(b, db, OWNER, 'goa', 'roles/poster2');
      b.set(doc(db, 'roles', 'poster2'), {
        name: 'P', caps: ['postNotices'], termDays: 365, campus: 'all', dept: 'all',
        createdBy: { email: OWNER, name: name(OWNER) }, updatedAt: serverTimestamp(), auditId, ...extra,
      });
      b.set(doc(db, 'heads', 'goa'), { v: { roles: increment(1) } }, { merge: true });
      return b.commit();
    };
    await assertFails(role({ noticeDepts: ['NOPE'] }));
    await assertFails(role({ noticeDepts: 'all' }));
    await assertSucceeds(role({ noticeDepts: ['ELEC', 'all'] }));
  });
});

describe('noticeDepts is the owner only', () => {
  const roleDoc = (db, actor, id, extra, { create = true } = {}) => {
    const b = writeBatch(db);
    const auditId = auditFor(b, db, actor, 'goa', `roles/${id}`);
    const data = {
      name: 'P', caps: ['postNotices'], termDays: 365, campus: 'goa', dept: 'ELEC',
      createdBy: { email: actor, name: name(actor) }, updatedAt: serverTimestamp(), auditId, ...extra,
    };
    if (create) b.set(doc(db, 'roles', id), data); else b.set(doc(db, 'roles', id), data);
    b.set(doc(db, 'heads', 'goa'), { v: { roles: increment(1) } }, { merge: true });
    return b.commit();
  };
  const MGR = 'f20231235@goa.bits-pilani.ac.in';
  const seedMgr = async () => {
    await customRole('mgr', ['manageRoles', 'postNotices'], 365, 'goa', 'ELEC');
    await customGrant(MGR, 'mgr');
  };
  const existing = (extra = {}) => seed((db) => setDoc(doc(db, 'roles', 'poster3'), {
    name: 'P', caps: ['postNotices'], termDays: 365, campus: 'goa', dept: 'ELEC',
    createdBy: { email: OWNER, name: name(OWNER) }, ...extra,
  }));
  test('create: admin and a dept-scoped manager cannot set it; the owner can', async () => {
    await seedMgr();
    for (const who of [ADMIN, MGR]) {
      await assertFails(roleDoc(as(who), who, 'poster3', { noticeDepts: ['ELEC'] }));
    }
    await assertSucceeds(roleDoc(as(OWNER), OWNER, 'poster3', { noticeDepts: ['ELEC'] }));
    // Control: the manager may create the same role without noticeDepts.
    await assertSucceeds(roleDoc(as(MGR), MGR, 'poster5', {}));
  });
  test('update: widen, set, remove are denied to them; unchanged is fine; the owner may', async () => {
    await seedMgr();
    await existing({ noticeDepts: ['ELEC'] });
    for (const who of [ADMIN, MGR]) {
      await assertFails(roleDoc(as(who), who, 'poster3', { noticeDepts: ['ELEC', 'all'] }, { create: false }));
      await assertFails(roleDoc(as(who), who, 'poster3', {}, { create: false }));
    }
    await assertSucceeds(roleDoc(as(OWNER), OWNER, 'poster3', {}, { create: false }));
    await seed((db) => setDoc(doc(db, 'roles', 'poster4'), {
      name: 'P', caps: ['postNotices'], termDays: 365, campus: 'goa', dept: 'ELEC', createdBy: { email: OWNER, name: name(OWNER) },
    }));
    for (const who of [ADMIN, MGR]) {
      await assertFails(roleDoc(as(who), who, 'poster4', { noticeDepts: ['ELEC'] }, { create: false }));
    }
  });
});

describe('marker, audit and shape', () => {
  test('marker: none, +2, another path; audit: missing, wrong path', async () => {
    const o = (extra) => post(as(OWNER), OWNER, 'goa', item(OWNER), extra);
    await assertFails(o({ bump: false }));
    {
      const db = as(OWNER);
      const b = writeBatch(db);
      const auditId = auditFor(b, db, OWNER, 'goa', 'notices/goa');
      b.set(doc(db, 'notices', 'goa'), { items: { [K]: item(OWNER) }, k: K, auditId });
      b.set(doc(db, 'heads', 'goa'), { v: { notices: increment(2) } }, { merge: true });
      await assertFails(b.commit());
    }
    {
      const db = as(OWNER);
      const b = writeBatch(db);
      const auditId = auditFor(b, db, OWNER, 'goa', 'notices/goa');
      b.set(doc(db, 'notices', 'goa'), { items: { [K]: item(OWNER) }, k: K, auditId });
      b.set(doc(db, 'heads', 'goa'), { v: { reps: increment(1) } }, { merge: true });
      await assertFails(b.commit());
    }
    await assertFails(o({ auditPath: 'notices/hyderabad' }));
    {
      const db = as(OWNER);
      const b = writeBatch(db);
      b.set(doc(db, 'notices', 'goa'), { items: { [K]: item(OWNER) }, k: K });
      headBump(b, db, 'goa');
      await assertFails(b.commit());
    }
    await assertSucceeds(o());
  });

  const bad = {
    'empty title': { title: '' },
    'title 61': { title: 'x'.repeat(61) },
    'body 401': { body: 'x'.repeat(401) },
    'until in the past': { until: days(-1) },
    'until 91 days': { until: days(91) },
    'at not server time': { at: Timestamp.fromMillis(Date.now() - 5000) },
    'by someone else': { by: { email: STUDENT, name: name(STUDENT) } },
    'push true': { push: true },
    'kind request': { kind: 'request' },
    'a third button': { btn: [1, 2, 3].map((i) => ({ label: `b${i}`, route: '/x' })) },
    'both route and url': { btn: [{ label: 'b', route: '/x', url: 'https://example.com/a' }] },
    'http url': { btn: [{ label: 'b', url: 'http://example.com/a' }] },
    'javascript url': { btn: [{ label: 'b', url: 'javascript:alert(1)' }] },
    'route //x': { btn: [{ label: 'b', route: '//x' }] },
    'extra key': { zzz: 1 },
  };
  for (const [label, extra] of Object.entries(bad)) {
    test(`refused: ${label}`, async () => {
      await assertFails(post(as(OWNER), OWNER, 'goa', item(OWNER, extra)));
    });
  }
  test('a max-size valid item passes', async () => {
    await assertSucceeds(post(as(OWNER), OWNER, 'goa', item(OWNER, {
      title: 'x'.repeat(60), body: 'y'.repeat(400), prio: 'high', until: days(89),
      btn: [{ label: 'Open', route: '/resources' }, { label: 'Read', url: 'https://example.com/a' }],
    })));
  });
  test('the 21st item fails', async () => {
    const items = Object.fromEntries(Array.from({ length: 20 }, (_, i) => [`seeded${String(i).padStart(3, '0')}`, old(OWNER)]));
    await seedNotices('goa', items);
    await assertFails(write(as(OWNER), OWNER, 'goa', { ...items, [K]: item(OWNER) }, K));
  });
  test('editing in place and adding two items fail', async () => {
    await seedNotices('goa', { [K]: old(OWNER) });
    await assertFails(write(as(OWNER), OWNER, 'goa', { [K]: item(OWNER, { title: 'Changed' }) }, K));
    await assertFails(write(as(OWNER), OWNER, 'goa', { [K]: old(OWNER), bbbbbbbb1: item(OWNER), cccccccc1: item(OWNER) }, 'bbbbbbbb1'));
  });
});

describe('removing', () => {
  const remove = (who) => write(as(who), who, 'goa', {}, K);
  test('the author, admin and owner remove', async () => {
    for (const who of [STUDENT_AUTHOR_FREE(), ADMIN_GOA, OWNER]) {
      await seedNotices('goa', { [K]: old(PRES, { dept: 'ELEC' }) });
      await assertSucceeds(remove(who));
    }
  });
  test('the president of the notice department removes another poster\'s; a CS notice not; a student not', async () => {
    await seedNotices('goa', { [K]: old(ADMIN_GOA, { dept: 'ELEC' }) });
    await assertSucceeds(remove(PRES));
    await seedNotices('goa', { [K]: old(ADMIN_GOA, { dept: 'CS' }) });
    await assertFails(remove(PRES));
    await assertFails(remove(STUDENT));
  });
  test('removal without a marker bump fails', async () => {
    await seedNotices('goa', { [K]: old(OWNER) });
    await assertFails(write(as(OWNER), OWNER, 'goa', {}, K, { bump: false }));
  });
});
function STUDENT_AUTHOR_FREE() { return PRES; }

describe('reading', () => {
  test('own campus yes; another campus no; list no; owner and admin any', async () => {
    await seedNotices('goa', {});
    await seedNotices('hyderabad', {});
    await assertSucceeds(getDoc(doc(as(STUDENT), 'notices', 'goa')));
    await assertFails(getDoc(doc(as(STUDENT), 'notices', 'hyderabad')));
    await assertFails(getDocs(collection(as(STUDENT), 'notices')));
    await assertSucceeds(getDoc(doc(as(OWNER), 'notices', 'hyderabad')));
    await assertSucceeds(getDoc(doc(as(ADMIN_GOA), 'notices', 'hyderabad')));
    await assertFails(getDoc(doc(as('x@gmail.com'), 'notices', 'goa')));
    await assertFails(getDoc(doc(as(OTHER), 'notices', 'goa')));
  });
  test('dubai is not a campus', async () => {
    await assertFails(post(as(OWNER), OWNER, 'dubai', item(OWNER)));
  });
});

// ---- inbox ----------------------------------------------------------------

const reqRef = `contributorRequests/goa|ELEC|${APPLICANT}`;
const CREATED = Timestamp.fromMillis(1790000000000);
const seedRequest = (extra = {}) => seed(async (db) => {
  await setDoc(doc(db, 'people', APPLICANT), { name: name(APPLICANT), campus: 'goa', firstSignIn: 1 });
  await setDoc(doc(db, 'contributors', APPLICANT), { username: 'applicant1', campus: 'goa', points: 0 });
  await setDoc(doc(db, ...reqRef.split('/')), {
    name: name(APPLICANT), email: APPLICANT, campus: 'goa', dept: 'ELEC', status: 'pending', createdAt: CREATED, ...extra,
  });
});
const inboxItem = (actor, extra = {}) => ({
  title: 'Request declined', body: 'Sorry', kind: 'request', ref: reqRef,
  by: { email: actor, name: name(actor) }, at: serverTimestamp(), until: days(30), ...extra,
});

/// The decision (declined/approved without grant) with an optional inbox item for [to].
function decideWithInbox(db, actor, { status = 'declined', to = APPLICANT, withItem = true, itemExtra = {}, decide = true, id = 'seedaudit1' } = {}) {
  const b = writeBatch(db);
  if (decide) {
    const auditId = auditFor(b, db, actor, 'goa', reqRef);
    if (id === 'seedaudit1') id = auditId;
    b.update(doc(db, ...reqRef.split('/')), { status, decidedBy: actor, decidedAt: serverTimestamp(), auditId });
    b.set(doc(db, 'heads', 'goa'), { v: { 'contributorRequests/ELEC': increment(1) } }, { merge: true });
  }
  if (withItem) b.set(doc(db, 'inbox', to, 'items', id), inboxItem(actor, itemExtra));
  return b.commit();
}

describe('inbox', () => {
  test('a revoke carries an inbox item beside the grant switch-off; without the switch-off it fails', async () => {
    const gid = `contributor|goa|goa|${APPLICANT}`;
    const seedApproved = () => seed(async (db) => {
      await setDoc(doc(db, 'people', APPLICANT), { name: name(APPLICANT), campus: 'goa', firstSignIn: 1 });
      await setDoc(doc(db, ...reqRef.split('/')), {
        name: name(APPLICANT), email: APPLICANT, campus: 'goa', dept: 'ELEC', status: 'approved', createdAt: CREATED,
      });
      await setDoc(doc(db, 'grants', gid), {
        role: 'contributor', campus: 'goa', scope: 'goa', email: APPLICANT, name: name(APPLICANT), dept: 'ELEC',
        active: true, expiresAt: Timestamp.fromDate(new Date('2100-01-01T00:00:00Z')),
      });
    });
    const revoke = (db, actor, { grant = true, reason = 'left the department', id = null } = {}) => {
      const b = writeBatch(db);
      let gAudit = 'noswitchoff1';
      if (grant) {
        gAudit = auditFor(b, db, actor, 'goa', `grants/${gid}`);
        b.update(doc(db, 'grants', gid), {
          active: false, auditId: gAudit, name: name(APPLICANT),
        });
      }
      b.update(doc(db, ...reqRef.split('/')), { status: 'withdrawn', reason });
      b.set(doc(db, 'heads', 'goa'), { v: { 'contributorRequests/ELEC': increment(1), ...(grant ? { grants: increment(1) } : {}) } }, { merge: true });
      b.set(doc(db, 'inbox', APPLICANT, 'items', id ?? gAudit), inboxItem(actor, { title: 'Access removed', body: reason }));
      return b.commit();
    };
    await seedApproved();
    await assertFails(revoke(as(PRES), PRES, { grant: false }));
    await assertFails(revoke(as(PRES), PRES, { reason: 'x'.repeat(201) }));
    await assertFails(revoke(as(PRES), PRES, { id: 'notTheAudit01' }));
    await assertSucceeds(revoke(as(PRES), PRES));
  });
  test('a decline carries an inbox item; without one it still passes (old clients)', async () => {
    await seedRequest();
    await assertSucceeds(decideWithInbox(as(PRES), PRES));
    await seedRequest();
    await assertSucceeds(decideWithInbox(as(ADMIN_GOA), ADMIN_GOA, { withItem: false }));
  });
  test('the item id is the decision\'s audit id: another id, or a second item, is denied', async () => {
    await seedRequest();
    await assertFails(decideWithInbox(as(PRES), PRES, { id: 'notTheAudit01' }));
    await assertSucceeds(decideWithInbox(as(PRES), PRES));
    // The item exists now: a second create with the same id is an update, denied.
    const aid = (await getDoc(doc(as(PRES), ...reqRef.split('/')))).data().auditId;
    const db = as(PRES);
    const b = writeBatch(db);
    b.set(doc(db, 'inbox', APPLICANT, 'items', aid), inboxItem(PRES));
    await assertFails(b.commit());
  });
  test('an approval with an inbox item needs the grant batch; a decline only the item', async () => {
    await seedRequest();
    await assertFails(decideWithInbox(as(PRES), PRES, { status: 'approved' }));
  });
  test('the item without a decision, for another person, or by a student fails', async () => {
    await seedRequest();
    await assertFails(decideWithInbox(as(PRES), PRES, { decide: false }));
    await assertFails(decideWithInbox(as(PRES), PRES, { to: STUDENT }));
    await assertFails(decideWithInbox(as(STUDENT), STUDENT, { decide: false }));
  });
  test('a hyderabad request: the goa admin decides and notifies (the lookup worst case)', async () => {
    const ref = `contributorRequests/hyderabad|ELEC|${APPLICANT.replace('goa', 'hyderabad')}`;
    const e = APPLICANT.replace('goa', 'hyderabad');
    await seed(async (db) => {
      await setDoc(doc(db, 'people', e), { name: name(e), campus: 'hyderabad', firstSignIn: 1 });
      await setDoc(doc(db, ...ref.split('/')), {
        name: name(e), email: e, campus: 'hyderabad', dept: 'ELEC', status: 'pending', createdAt: CREATED,
      });
    });
    const db = as(ADMIN_GOA);
    const b = writeBatch(db);
    const auditId = auditFor(b, db, ADMIN_GOA, 'hyderabad', ref);
    b.update(doc(db, ...ref.split('/')), { status: 'declined', decidedBy: ADMIN_GOA, decidedAt: serverTimestamp(), auditId });
    b.set(doc(db, 'heads', 'hyderabad'), { v: { 'contributorRequests/ELEC': increment(1) } }, { merge: true });
    b.set(doc(db, 'inbox', e, 'items', auditId), inboxItem(ADMIN_GOA, { ref }));
    await assertSucceeds(b.commit());
  });
  test('a second item later within an hour passes; after two hours it fails', async () => {
    await seedRequest({ status: 'declined', decidedBy: PRES, auditId: 'seedaudit1', decidedAt: Timestamp.fromMillis(Date.now() - 30 * 60000) });
    await assertSucceeds(decideWithInbox(as(PRES), PRES, { decide: false }));
    await seedRequest({ status: 'declined', decidedBy: PRES, auditId: 'seedaudit1', decidedAt: Timestamp.fromMillis(Date.now() - 2 * 3600000) });
    await assertFails(decideWithInbox(as(PRES), PRES, { decide: false }));
  });
  test('reads: the person reads their own; others and the owner do not', async () => {
    await seed((db) => setDoc(doc(db, 'inbox', APPLICANT, 'items', 'iiiiiiii1'), { title: 't' }));
    const ref = doc(as(APPLICANT), 'inbox', APPLICANT, 'items', 'iiiiiiii1');
    await assertSucceeds(getDoc(ref));
    await assertSucceeds(getDocs(collection(as(APPLICANT), 'inbox', APPLICANT, 'items')));
    for (const who of [STUDENT, PRES, OWNER]) {
      await assertFails(getDoc(doc(as(who), 'inbox', APPLICANT, 'items', 'iiiiiiii1')));
      await assertFails(getDocs(collection(as(who), 'inbox', APPLICANT, 'items')));
    }
  });
  test('no update, no delete, for anyone', async () => {
    await seed((db) => setDoc(doc(db, 'inbox', APPLICANT, 'items', 'iiiiiiii1'), { title: 't' }));
    for (const who of [APPLICANT, OWNER, ADMIN_GOA, PRES]) {
      const ref = doc(as(who), 'inbox', APPLICANT, 'items', 'iiiiiiii1');
      await assertFails(updateDoc(ref, { title: 'x' }));
      await assertFails(deleteDoc(ref));
    }
  });
});
