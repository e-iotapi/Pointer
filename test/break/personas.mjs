// The persona matrix shared by every break test. Deterministic and built on the fly:
// JS imports this module, Dart runs `node test/break/personas.mjs --print`. Plain
// `node test/break/personas.mjs` writes personas.json, a git-ignored copy to read. When tools/prod_mirror/synth.mjs
// lands, map its personas onto this shape (same `kind`/`state`/`activity` words).
import { writeFileSync } from 'node:fs';

export const CAMPUSES = ['goa', 'hyderabad', 'pilani', 'dubai'];
export const ACTIVITIES = [
  'cgpa-only', 'marks', 'timetable', 'review-writer', 'active-contributor',
  'volunteer', 'dual-degree', 'brand-new', 'dormant',
];
export const STATES = ['live', 'soon', 'expired', 'revoked', 'handed'];
/// Which states leave the grant working.
export const LIVE_STATES = ['live', 'soon', 'handed'];
/// Days from now the grant lapses, per state (revoked: still unexpired, active=false).
export const EXPIRY_DAYS = { live: 100, soon: 2, expired: -3, revoked: 100, handed: 1 };

/// One department and course per campus: the targets a grant is made at.
export const TARGET = {
  goa: { dept: 'ELEC', course: 'EEE F211', programme: 'A3' },
  hyderabad: { dept: 'CS', course: 'CS F211', programme: 'A7' },
  pilani: { dept: 'ME', course: 'ME F211', programme: 'A4' },
  dubai: { dept: 'MF', course: 'MF F211', programme: 'AB' },
};

/// The caps a custom role holds in the fixtures: a mix of dept, campus and everywhere rows.
export const CUSTOM_CAPS = ['moderateReviews', 'courseStructures', 'courseResources', 'readAuditAndRoster', 'contribute', 'publicContact'];

let n = 0;
const emailAt = (campus, prefix = 'f') => `${prefix}${2020 + (n % 6)}${String(1000 + ++n).padStart(4, '0')}@${campus}.bits-pilani.ac.in`;

const grant = (role, campus, state, extra = {}) => {
  const t = TARGET[campus] ?? TARGET.goa;
  const scope = { admin: 'all', dept: t.dept, course: t.course, contributor: campus, custom: 'role' }[role];
  return { role, campus: role === 'admin' ? 'all' : campus, scope, state, ...(role === 'dept' ? { programme: t.programme } : {}), ...extra };
};
const customDef = (campus, kind) => ({
  id: `cust-${kind}-${campus}`, caps: CUSTOM_CAPS,
  campus: kind === 'all' ? 'all' : campus,
  dept: kind === 'dept' ? TARGET[campus].dept : 'all',
});

/// [label, grants builder] of the single-role kinds; `states` limits meaningless states.
const KINDS = [
  { kind: 'student', states: ['none'], grants: () => [] },
  { kind: 'cr', states: STATES.slice(0, 4), grants: (c, s) => [grant('course', c, s)] },
  { kind: 'president', states: STATES, grants: (c, s) => [grant('dept', c, s)] },
  { kind: 'secretary', states: STATES, grants: (c, s) => [grant('dept', c, s, { secretary: true })] },
  { kind: 'admin', states: STATES.slice(0, 4), grants: (c, s) => [grant('admin', c, s)] },
  { kind: 'contributor', states: ['pending', 'live', 'revoked'], grants: (c, s) => s === 'pending' ? [] : [grant('contributor', c, s)] },
  ...['dept', 'campus', 'all'].map((scope) => ({
    kind: `custom-${scope}`, states: STATES.slice(0, 4),
    grants: (c, s) => [grant('custom', c, s, { roleId: `cust-${scope}-${c}` })],
    roles: (c) => [customDef(c, scope)],
  })),
];

export function build() {
  n = 0;
  const personas = [];
  const add = (p) => personas.push({
    id: `p${String(personas.length + 1).padStart(4, '0')}`, owner: false, student: true, bits: true,
    grants: [], roles: [], activity: ACTIVITIES[personas.length % ACTIVITIES.length], multi: false,
    ...p,
  });
  // 1. Single-role personas: campus x kind x state, activities rotated through all nine.
  for (const campus of CAMPUSES) for (const k of KINDS) for (const state of k.states) {
    for (let a = 0; a < ACTIVITIES.length; a++) {
      add({
        email: emailAt(campus), campus, kind: k.kind, state, activity: ACTIVITIES[a],
        grants: k.grants(campus, state), roles: k.roles?.(campus) ?? [],
      });
    }
  }
  // 2. Multi-role people.
  const multi = (label, campus, grants, roles = [], extra = {}) => add({
    email: emailAt(campus), campus, kind: label, state: 'live', multi: true, grants, roles, ...extra,
  });
  for (const c of CAMPUSES) {
    multi('president+cr', c, [grant('dept', c, 'live'), grant('course', c, 'live')]);
    multi('admin+president', c, [grant('admin', c, 'live'), grant('dept', c, 'live')]);
    multi('admin+president-expired', c, [grant('admin', c, 'live'), grant('dept', c, 'expired')]);
    multi('admin-expired+president', c, [grant('admin', c, 'expired'), grant('dept', c, 'live')]);
    multi('cr+contributor+custom', c, [grant('course', c, 'live'), grant('contributor', c, 'live'),
      grant('custom', c, 'live', { roleId: `cust-dept-${c}` })], [customDef(c, 'dept')]);
    multi('cr+custom-expired', c, [grant('course', c, 'live'), grant('custom', c, 'expired', { roleId: `cust-all-${c}` })],
      [customDef(c, 'all')]);
    multi('president+custom-campus', c, [grant('dept', c, 'live'), grant('custom', c, 'live', { roleId: `cust-campus-${c}` })],
      [customDef(c, 'campus')]);
    multi('cr-two-courses', c, [grant('course', c, 'live'), { ...grant('course', c, 'live'), scope: 'CS F301' }]);
    for (const other of CAMPUSES.filter((o) => o !== c)) {
      multi('cross-campus president+cr', c, [grant('dept', c, 'live'), grant('course', other, 'live')], [], { other });
    }
  }
  // 3. Owners, non-BITS people, faculty, hostile addresses.
  const nonBits = (email, kind, extra = {}) => add({ email, campus: null, kind, state: 'live', student: false, bits: false, ...extra });
  nonBits('owner.gmail@gmail.com', 'owner-non-bits', { owner: true });
  nonBits('owner2@example.org', 'owner-non-bits-president', { owner: true, grants: [grant('dept', 'goa', 'live')] });
  nonBits('outsider@gmail.com', 'outsider');
  nonBits('outsider.admin@gmail.com', 'outsider-with-admin-grant', { grants: [grant('admin', 'goa', 'live')] });
  nonBits('Owner.Mixed@Gmail.com', 'owner-mixed-case', { owner: true });
  nonBits('revoked.owner@gmail.com', 'owner-revoked', { owner: false, ownerRevoked: true });
  for (const c of CAMPUSES) {
    const fac = `rmenon@${c}.bits-pilani.ac.in`;
    add({ email: fac, campus: c, kind: 'faculty', state: 'live', student: false });
    add({ email: `fac.admin@${c}.bits-pilani.ac.in`, campus: c, kind: 'faculty-with-admin-grant', state: 'live', student: false, grants: [grant('admin', c, 'live')] });
    add({ email: `fac.pres@${c}.bits-pilani.ac.in`, campus: c, kind: 'faculty-with-president-grant', state: 'live', student: false, grants: [grant('dept', c, 'live')] });
    add({ email: `fac.cust@${c}.bits-pilani.ac.in`, campus: c, kind: 'faculty-with-custom-grant', state: 'live', student: false,
      grants: [grant('custom', c, 'live', { roleId: `cust-all-${c}` })], roles: [customDef(c, 'all')] });
    add({ email: `owner.${c}@${c}.bits-pilani.ac.in`, campus: c, kind: 'owner-bits', state: 'live', owner: true, student: false });
    add({ email: `F20230999@${c.toUpperCase()}.BITS-PILANI.AC.IN`, campus: c, kind: 'uppercase-address', state: 'live' });
  }
  return personas;
}

export const PERSONAS = build();

/// A persona's role signature: what decides routes and rules (activity does not).
export const signature = (p) => JSON.stringify([p.campus, p.kind, p.state, p.owner, p.student, p.bits, p.grants, p.roles, p.other]);
export const classes = () => { const m = new Map(); for (const p of PERSONAS) if (!m.has(signature(p))) m.set(signature(p), p); return [...m.values()]; };

/// Whether [g] works right now.
export const liveGrant = (g) => LIVE_STATES.includes(g.state);

if (process.argv[1] === new URL(import.meta.url).pathname) {
  const json = JSON.stringify({ personas: PERSONAS }, null, 1) + '\n';
  if (process.argv.includes('--print')) process.stdout.write(json);
  else {
    writeFileSync(new URL('./personas.json', import.meta.url), json);
    console.log(`${PERSONAS.length} personas, ${classes().length} role classes`);
  }
}
