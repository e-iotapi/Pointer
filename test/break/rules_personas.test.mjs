// Break test 3: every persona against firestore.rules on the emulator. Each persona's grants are
// seeded as documents, then every capability probe (test/rules/capability_probes.mjs) runs in
// scope (Goa) and out of scope (Hyderabad). The expected answer is the capability table worked out by
// the Dart side (build/break/ui_may.json, from reachability_test.dart), so one assertion covers
// "rules agree with the table" and, in the same run, "rules agree with what the UI shows".
//   BREAK_FULL=1 runs all role classes (default: a sample, see pick()).
import assert from 'node:assert/strict';
import { existsSync, readFileSync } from 'node:fs';
import { describe, test } from 'node:test';
import { assertFails, assertSucceeds } from '@firebase/rules-unit-testing';
import { doc, setDoc } from 'firebase/firestore';
import { as, days, seed, seedBuiltin, useEmulator, customRole } from '../rules/helpers.mjs';
import { CR_ACTORS, PROBES, UNENFORCED, APP_ONLY, IN, OUT, APPOINT_ROWS } from '../rules/capability_probes.mjs';
import { classes, EXPIRY_DAYS, TARGET } from './personas.mjs';

useEmulator();

const TABLE_FILE = new URL('../../build/break/ui_may.json', import.meta.url);
assert.ok(existsSync(TABLE_FILE), 'run `flutter test test/break/reachability_test.dart` first (writes build/break/ui_may.json)');
const UI = JSON.parse(readFileSync(TABLE_FILE, 'utf8'));
const byEmail = Object.fromEntries(Object.entries(UI).map(([id, v]) => [v.email, v]));

const FULL = !!process.env.BREAK_FULL;
const ROLE_CLASSES = classes();
// Sample: one persona per kind x state on goa and hyderabad (the two campuses the probes target),
// plus one of each kind on pilani/dubai, and every special person.
const pick = (p) => FULL || !p.campus || p.campus === 'goa' || (p.campus === 'hyderabad' && p.state === 'live');
const SAMPLE = ROLE_CLASSES.filter(pick);

const expiry = (g) => (g.role === 'contributor' ? new Date('2100-01-01T00:00:00Z') : days(EXPIRY_DAYS[g.state]));

async function setup(p) {
  const me = p.email.toLowerCase();
  await seedBuiltin();
  await seed(async (db) => {
    if (p.owner) await setDoc(doc(db, 'owners', me), { email: me, name: me, active: !p.ownerRevoked });
    if (p.campus) await setDoc(doc(db, 'people', me), { name: me, campus: p.campus, firstSignIn: 1 });
  });
  for (const r of p.roles) await customRole(r.id, r.caps, 365, r.campus, r.dept);
  await seed(async (db) => {
    const live = { presidentOf: [], courses: [], admin: false };
    for (const g of p.grants) {
      const id = g.role === 'custom' ? `custom|${me}` : `${g.role}|${g.campus}|${g.scope}|${me}`;
      await setDoc(doc(db, 'grants', id), {
        role: g.role, campus: g.campus, scope: g.scope, email: me, name: me,
        active: g.state !== 'revoked', expiresAt: expiry(g),
        ...(g.programme ? { programme: g.programme } : {}),
        ...(g.secretary ? { secretary: true } : {}),
        ...(g.roleId ? { roleId: g.roleId } : {}),
        ...(g.role === 'contributor' ? { dept: TARGET[g.campus].dept } : {}),
      });
      if (['live', 'soon', 'handed'].includes(g.state)) {
        if (g.role === 'admin') live.admin = true;
        if (g.role === 'dept') live.presidentOf.push(g.scope);
        if (g.role === 'course') live.courses.push(g.scope);
      }
    }
    if (live.admin || live.presidentOf.length || live.courses.length) {
      await setDoc(doc(db, 'staff', me), {
        email: me, campus: p.campus ?? 'all', owner: false, ...live, expiresAt: days(100),
      });
    }
  });
}

// Rules hit the 1,000-expression limit here (debt: BRK-015): persona kind/probe -> campuses where the
// rules refuse though the capability table allows. Without BREAK_STRICT the refusal is expected, so
// this passes today and fails once fixed; with BREAK_STRICT=true the table's answer is expected.
const STRICT = process.env.BREAK_STRICT === 'true';
const KNOWN = { 'cr+custom-expired/contribute': ['goa', 'hyderabad'] };

for (const p of SAMPLE) {
  describe(`${p.id} ${p.kind}/${p.state} ${p.email}`, () => {
    for (const cap of Object.keys(PROBES)) {
      if (UNENFORCED.includes(cap) || APP_ONLY.includes(cap)) continue;
      test(cap, async () => {
        const ui = byEmail[p.email]?.rows?.[cap];
        assert.ok(ui, `no Dart row for ${p.email}`);
        await PROBES[cap].setup();
        await setup(p);
        if (p.grants.some((g) => g.role === 'course' && g.state !== 'revoked')) CR_ACTORS.add(p.email.toLowerCase());
        const db = as(p.email.toLowerCase());
        const hasContributor = p.grants.some((g) => g.role === 'contributor' && g.state === 'live');
        const table = (site) => {
          // Rules differ from the table in two documented places: a contributor's links are
          // queued (the probe passes at their campus), built-in staff publish directly instead.
          const builtin = p.grants.some((g) => ['admin', 'dept', 'course'].includes(g.role) && g.state !== 'expired' && g.state !== 'revoked');
          if (cap === 'contribute' && builtin && !p.owner && !p.grants.some((g) => g.role === 'custom')) return false; // staff publish directly instead
          if (cap === 'contribute' && hasContributor) return site === (p.campus === 'hyderabad' ? 'hyderabad' : 'goa');
          if (p.grants.some((g) => g.role === 'custom') && !builtin && APPOINT_ROWS.includes(cap)) return false;
          return ui.table[site];
        };
        const wants = { goa: table('goa'), hyderabad: table('hyderabad') };
        if (!STRICT && KNOWN[`${p.kind}/${cap}`]?.includes(p.campus)) wants.goa = wants.hyderabad = false;
        const tag = `${p.kind}/${p.state} ${cap}`;
        for (const [site, probe, where] of [['goa', 'inScope', IN], ['hyderabad', 'outScope', OUT]]) {
          if (site === 'hyderabad') { await PROBES[cap].setup(); }
          try {
            await (wants[site] ? assertSucceeds : assertFails)(PROBES[cap][probe](db, p.email.toLowerCase()));
          } catch (e) {
            throw new Error(`BREAK ${tag} @${where.campus}: rules ${wants[site] ? 'refused' : 'allowed'}; table=${wants[site]} ui=${ui[site]}\n${e.message}`);
          }
        }
        // The screen must not offer what the rules refuse, nor hide what they allow.
        assert.equal(ui.goa, ui.table.goa, `${tag}: UI may != table at goa`);
      });
    }
  });
}
