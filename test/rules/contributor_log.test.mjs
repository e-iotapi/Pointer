// The contributor log (docs/topics/03_roles_and_rules.md): contributor submissions
// and decisions may name an entry in contributorLog instead of the main audit
// log. Both shapes are accepted (the stable app still writes the audit one).
import { beforeEach, describe, test } from 'node:test';
import { assertFails, assertSucceeds } from '@firebase/rules-unit-testing';
import {
  Timestamp, collection, deleteDoc, deleteField, doc, getDocs, increment, limit, orderBy, query, serverTimestamp, setDoc, where, writeBatch,
} from 'firebase/firestore';
import { CUSTOM, customGrant, customRole, ADMIN_GOA, days, OTHER, PRES, STUDENT, as, adminGoa, name, nameFor, seed, seedName, useEmulator } from './helpers.mjs';

useEmulator();
beforeEach(() => adminGoa());

const C = 'f20230777@goa.bits-pilani.ac.in';
const SENTINEL = Timestamp.fromDate(new Date('2100-01-01T00:00:00Z'));
const reqId = (e, dept = 'ELEC') => `goa|${dept}|${e}`;
const gid = (e) => `contributor|goa|goa|${e}`;
const bumps = (b, db, paths) =>
  b.set(doc(db, 'heads', 'goa'), { v: Object.fromEntries(paths.map((p) => [p, increment(1)])) }, { merge: true });

/// One log entry in [b]: shape 'log' (contributorLog) or 'audit' (the old one).
function entry(b, db, shape, actor, path, o = {}) {
  const ref = doc(collection(db, shape === 'log' ? 'contributorLog' : 'audit'));
  const base = { actor: { email: actor, name: name(actor), role: 'test' }, action: 'x', path, campus: 'goa', at: serverTimestamp() };
  b.set(ref, shape === 'log'
    ? { ...base, summary: 'x', dept: 'ELEC', subject: C, ...o }
    : base);
  return ref.id;
}

const apply = async (e, dept = 'ELEC') => {
  await seedName(e);
  const db = as(e);
  const b = writeBatch(db);
  b.set(doc(db, 'contributorRequests', reqId(e, dept)), {
    name: name(e), email: e, campus: 'goa', dept, status: 'pending', createdAt: serverTimestamp(),
    username: nameFor(e),
  });
  bumps(b, db, [`contributorRequests/${dept}`]);
  await b.commit();
};

function decide(shape, actor, e, status, { o = {}, grantO = {} } = {}) {
  const db = as(actor);
  const b = writeBatch(db);
  const auditId = entry(b, db, shape, actor, `contributorRequests/${reqId(e)}`, { subject: e, ...o });
  b.update(doc(db, 'contributorRequests', reqId(e)), {
    status, decidedBy: actor, decidedAt: serverTimestamp(), auditId,
  });
  const paths = ['contributorRequests/ELEC'];
  if (status === 'approved') {
    const ga = entry(b, db, shape, actor, `grants/${gid(e)}`, { subject: e, ...grantO });
    b.set(doc(db, 'grants', gid(e)), {
      role: 'contributor', campus: 'goa', scope: 'goa', email: e, name: name(e), dept: 'ELEC',
      active: true, expiresAt: SENTINEL, grantedBy: { email: actor, name: name(actor) },
      grantedAt: serverTimestamp(), auditId: ga,
    });
    paths.push('grants');
  }
  bumps(b, db, paths);
  return b.commit();
}

const seedContributor = (e = C) => seed(async (db) => {
  await setDoc(doc(db, 'people', e), { name: name(e), campus: 'goa', firstSignIn: 1 });
  await setDoc(doc(db, 'grants', gid(e)), {
    role: 'contributor', campus: 'goa', scope: 'goa', email: e, name: name(e), dept: 'ELEC',
    active: true, expiresAt: SENTINEL,
  });
});

const link = (extra = {}) => ({
  title: 'Notes', url: 'https://drive.google.com/x', host: 'drive.google.com', kind: 'folder',
  campus: 'goa', department: 'ELEC', scope: 'department', courseIds: [], pinnedToDepartment: false,
  removed: false, actingFor: '', ...extra,
});
const copyOf = (r) => Object.fromEntries(Object.entries({
  title: r.title, url: r.url, department: r.department, scope: r.scope,
  courseIds: r.courseIds, pinnedToDepartment: r.pinnedToDepartment,
  approved: r.approved, publishedAt: r.publishedAt,
}).filter(([, v]) => v !== undefined));

function submit(shape, actor, rid, o = {}) {
  const db = as(actor);
  const b = writeBatch(db);
  const auditId = entry(b, db, shape, actor, `resources/${rid}`, { subject: actor, ...o });
  const r = link({ approved: false, publishedAt: serverTimestamp(), batchId: 'b1' });
  b.set(doc(db, 'resources', rid), { ...r, addedBy: { email: actor, name: name(actor) }, addedAt: serverTimestamp(), auditId });
  b.set(doc(db, 'resourceVersions', 'goa'), { v: 1, k: rid, links: { [rid]: copyOf(r) } }, { merge: true });
  b.set(doc(db, 'pending', 'goa|ELEC'), {
    batches: { b1: { email: actor, username: 'cee', at: serverTimestamp(), links: { [rid]: { title: r.title, url: r.url } } } },
    b: 'b1', k: rid,
  }, { merge: true });
  bumps(b, db, ['resources', 'pending/ELEC']);
  return b.commit();
}

async function seedPending(rid, { approved = false } = {}) {
  await seed(async (db) => {
    const at = Timestamp.fromMillis(Date.now() - 864e5);
    await setDoc(doc(db, 'resources', rid), {
      ...link({ approved, publishedAt: at, batchId: 'b1' }),
      addedBy: { email: C, name: name(C) }, addedAt: at, auditId: 'x',
    });
    await setDoc(doc(db, 'resourceVersions', 'goa'), { v: 5, links: { [rid]: copyOf(link({ approved, publishedAt: at })) } });
    if (!approved) {
      await setDoc(doc(db, 'pending', 'goa|ELEC'), {
        batches: { b1: { email: C, username: 'cee', at, links: { [rid]: { title: 'Notes', url: 'https://drive.google.com/x' } } } },
      });
    }
  });
}

async function approveLink(shape, actor, rid, o = {}) {
  const db = as(actor);
  const b = writeBatch(db);
  const auditId = entry(b, db, shape, actor, `resources/${rid}`, { subject: C, ...o });
  b.update(doc(db, 'resources', rid), { approved: true, auditId });
  b.update(doc(db, 'resourceVersions', 'goa'), { v: 6, k: rid, [`links.${rid}.approved`]: true });
  b.update(doc(db, 'pending', 'goa|ELEC'), { 'batches.b1': deleteField(), b: 'b1', k: rid });
  b.set(doc(db, 'contributors', C), { campus: 'goa', points: 4, lastLink: rid });
  bumps(b, db, ['resources', 'pending/ELEC']);
  return b.commit();
}

for (const shape of ['audit', 'log']) {
  describe(`shape: ${shape}`, () => {
    test('approve and decline a request', async () => {
      await apply(STUDENT);
      await assertSucceeds(decide(shape, PRES, STUDENT, 'approved'));
    });
    test('decline', async () => {
      await apply(STUDENT);
      await assertSucceeds(decide(shape, PRES, STUDENT, 'declined'));
    });
    test('a contributor submits a link', async () => {
      await seedContributor();
      await assertSucceeds(submit(shape, C, 'r1'));
    });
    test('an approver approves a queued link', async () => {
      await seedContributor();
      await seedPending('r1');
      await assertSucceeds(approveLink(shape, PRES, 'r1'));
    });
  });
}

describe('the contributor log', () => {
  test('a contributor edits their own approved link, logged in the contributor log', async () => {
    await seedContributor();
    await seedPending('r1', { approved: true });
    const db = as(C);
    const b = writeBatch(db);
    const auditId = entry(b, db, 'log', C, 'resources/r1', { subject: C });
    b.update(doc(db, 'resources', 'r1'), { title: 'New', auditId });
    b.update(doc(db, 'resourceVersions', 'goa'), { v: 6, k: 'r1', 'links.r1.title': 'New' });
    bumps(b, db, ['resources']);
    await assertSucceeds(b.commit());
  });

  test('staff changing an ordinary approved link cannot use it', async () => {
    await seedContributor();
    await seedPending('r1', { approved: true });
    const db = as(PRES);
    const b = writeBatch(db);
    const auditId = entry(b, db, 'log', PRES, 'resources/r1', { subject: C });
    b.update(doc(db, 'resources', 'r1'), { title: 'New', auditId });
    b.update(doc(db, 'resourceVersions', 'goa'), { v: 6, k: 'r1', 'links.r1.title': 'New' });
    bumps(b, db, ['resources']);
    await assertFails(b.commit());
  });

  test('a custom role with Contribute edits its own approved link, in either log', async () => {
    await customRole('contrib', ['contribute'], 365, 'goa', 'ELEC');
    await customGrant(CUSTOM, 'contrib');
    await seed(async (db) => {
      const at = Timestamp.fromMillis(Date.now() - 864e5);
      await setDoc(doc(db, 'resources', 'r9'), {
        ...link({ approved: true, publishedAt: at, batchId: 'b1' }),
        addedBy: { email: CUSTOM, name: name(CUSTOM) }, addedAt: at, auditId: 'x',
      });
      await setDoc(doc(db, 'resourceVersions', 'goa'), { v: 5, links: { r9: copyOf(link({ approved: true, publishedAt: at })) } });
    });
    for (const shape of ['audit', 'log']) {
      const db = as(CUSTOM);
      const b = writeBatch(db);
      const auditId = entry(b, db, shape, CUSTOM, 'resources/r9', { subject: CUSTOM });
      b.update(doc(db, 'resources', 'r9'), { title: `New ${shape}`, auditId });
      b.update(doc(db, 'resourceVersions', 'goa'), { v: 6, k: 'r9', 'links.r9.title': `New ${shape}` });
      bumps(b, db, ['resources']);
      await assertSucceeds(b.commit());
      await seed((d) => setDoc(doc(d, 'resourceVersions', 'goa'), { v: 5, links: { r9: { ...copyOf(link({ approved: true })), title: `New ${shape}` } } }, { merge: true }));
    }
  });

  test('revoke in the contributor log', async () => {
    await seedContributor();
    const db = as(PRES);
    const b = writeBatch(db);
    const auditId = entry(b, db, 'log', PRES, `grants/${gid(C)}`, { subject: C });
    b.update(doc(db, 'grants', gid(C)), {
      active: false, auditId, grantedBy: { email: PRES, name: name(PRES) }, grantedAt: serverTimestamp(), name: name(C),
    });
    bumps(b, db, ['grants']);
    await assertSucceeds(b.commit());
  });

  test('a revoke notice item named by the contributor log entry id', async () => {
    await seedContributor();
    await seed((db) => setDoc(doc(db, 'contributorRequests', reqId(C)), {
      name: name(C), email: C, campus: 'goa', dept: 'ELEC', status: 'approved', createdAt: new Date(),
    }));
    for (const shape of ['log', 'audit']) {
      const db = as(PRES);
      const b = writeBatch(db);
      const auditId = entry(b, db, shape, PRES, `grants/${gid(C)}`, { subject: C });
      b.update(doc(db, 'grants', gid(C)), { active: false, auditId, name: name(C) });
      b.update(doc(db, 'contributorRequests', reqId(C)), { status: 'withdrawn' });
      b.set(doc(db, 'inbox', C, 'items', auditId), {
        title: 'Access removed', body: 'x', kind: 'request', ref: `contributorRequests/${reqId(C)}`,
        by: { email: PRES, name: name(PRES) }, at: serverTimestamp(), until: days(30),
      });
      bumps(b, db, ['grants', 'contributorRequests/ELEC']);
      await assertSucceeds(b.commit());
      await seed(async (d) => {
        await setDoc(doc(d, 'grants', gid(C)), { role: 'contributor', campus: 'goa', scope: 'goa', email: C, name: name(C), dept: 'ELEC', active: true, expiresAt: SENTINEL });
        await setDoc(doc(d, 'contributorRequests', reqId(C)), { name: name(C), email: C, campus: 'goa', dept: 'ELEC', status: 'approved', createdAt: new Date() });
        await deleteDoc(doc(d, 'inbox', C, 'items', auditId));
      });
    }
  });

  test('an entry is bound to its document, actor, campus, department and subject', async () => {
    await apply(STUDENT);
    await assertFails(decide('log', PRES, STUDENT, 'approved', { o: { campus: 'pilani' } }));
    await assertFails(decide('log', PRES, STUDENT, 'approved', { o: { dept: 'CS' } }));
    await assertFails(decide('log', PRES, STUDENT, 'approved', { o: { subject: OTHER } }));
    await assertFails(decide('log', PRES, STUDENT, 'approved', { o: { extra: 1 } }));
    await assertFails(decide('log', PRES, STUDENT, 'approved', { o: { actor: { email: ADMIN_GOA, name: name(ADMIN_GOA) } } }));
    await assertSucceeds(decide('log', PRES, STUDENT, 'approved'));
  });

  test('an entry cannot stand alone, or describe another kind of document', async () => {
    await apply(STUDENT);
    const db = as(PRES);
    const lone = writeBatch(db);
    entry(lone, db, 'log', PRES, `contributorRequests/${reqId(STUDENT)}`);
    await assertFails(lone.commit());
    const claim = writeBatch(db);
    const auditId = entry(claim, db, 'log', PRES, 'courseClaims/goa|GEN1');
    claim.set(doc(db, 'courseClaims', 'goa|GEN1'), {
      campus: 'goa', courseId: 'GEN1', dept: 'ELEC', by: { email: PRES, name: name(PRES) }, at: serverTimestamp(), auditId,
    });
    bumps(claim, db, ['courseClaims']);
    await assertFails(claim.commit());
  });

  test('an entry from an earlier batch cannot be reused', async () => {
    await apply(STUDENT);
    const db = as(PRES);
    const first = writeBatch(db);
    const id = entry(first, db, 'log', PRES, `contributorRequests/${reqId(STUDENT)}`, { subject: STUDENT });
    first.update(doc(db, 'contributorRequests', reqId(STUDENT)), {
      status: 'declined', decidedBy: PRES, decidedAt: serverTimestamp(), auditId: id,
    });
    bumps(first, db, ['contributorRequests/ELEC']);
    await assertSucceeds(first.commit());
    await apply(STUDENT);
    const again = writeBatch(db);
    again.update(doc(db, 'contributorRequests', reqId(STUDENT)), {
      status: 'declined', decidedBy: PRES, decidedAt: serverTimestamp(), auditId: id,
    });
    bumps(again, db, ['contributorRequests/ELEC']);
    await assertFails(again.commit());
  });

  test('entries are never changed or deleted', async () => {
    await apply(STUDENT);
    await decide('log', PRES, STUDENT, 'declined');
    const db = as(PRES);
    const q = await getDocs(query(collection(db, 'contributorLog'), where('campus', '==', 'goa'), where('dept', '==', 'ELEC'), orderBy('at', 'desc'), limit(50)));
    const id = q.docs[0].id;
    await assertFails(setDoc(doc(db, 'contributorLog', id), { summary: 'y' }, { merge: true }));
    await assertFails(writeBatch(db).delete(doc(db, 'contributorLog', id)).commit());
  });

  test('read by the approvers of that department, nobody else', async () => {
    await apply(STUDENT);
    await decide('log', PRES, STUDENT, 'declined');
    const q = (who, dept = 'ELEC') =>
      getDocs(query(collection(as(who), 'contributorLog'), where('campus', '==', 'goa'), where('dept', '==', dept), orderBy('at', 'desc'), limit(50)));
    const got = await assertSucceeds(q(PRES));
    if (got.size !== 1) throw new Error(`expected 1 entry, got ${got.size}`);
    await assertSucceeds(q(ADMIN_GOA));
    await assertFails(q(PRES, 'CS'));
    await assertFails(q(STUDENT));
    await assertFails(q(OTHER));
  });
});
