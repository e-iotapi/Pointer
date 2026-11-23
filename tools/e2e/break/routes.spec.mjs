// Break test 5a: every seeded account against the role pages, signed in with ?as=.
// A route either opens (the URL stays) or redirects Home (the URL changes), exactly as the
// table in agent_instructions/ARCHITECTURE.md §4 says; none shows an error string.
import { readFileSync } from 'node:fs';
import { expect, test } from '@playwright/test';
import { assertNoErrors, goto, signInRaw } from '../specs/helpers.mjs';
import { signInSettled } from './helpers.mjs';

const ACCOUNTS = JSON.parse(readFileSync(new URL('../../../test_env/accounts.json', import.meta.url), 'utf8')).accounts;
const live = (r) => !(r.expiresInDays < 0);
const has = (a, role) => (a.roles ?? []).some((r) => r.role === role && live(r));

// [route, who opens it]. `maintain` pages ask the holder's own campus (Decision 11): the seeded
// admin is on Pilani, so Goa's pages stay shut to them.
const STUDENT = ['/home', '/stats', '/calendar', '/settings', '/more', '/more/resources', '/more/reviews',
  '/more/leaderboard', '/more/contribute', '/more/representatives'];
const OWNER_ONLY = ['/admin/owners', '/admin/publish', '/admin/analytics', '/admin/open-as', '/campus'];
const ADMIN_UP = ['/admin/people', '/admin/roles', '/admin/contact', '/admin/course-tools', '/admin/reviews', '/admin/approvals'];
const PRESIDENT_UP = ['/admin', '/admin/audit', '/admin/roster', '/admin/professors/merge', '/admin/grant'];

function expected(a, route) {
  if (STUDENT.includes(route)) return true;
  if (a.owner) return true;
  if (OWNER_ONLY.includes(route)) return false;
  if (has(a, 'admin')) {
    if (route.startsWith('/maintain/goa')) return false; // admin is on Pilani
    return true;
  }
  if (route === '/roles') return (a.roles ?? []).some((r) => live(r));
  if (has(a, 'dept')) {
    const r = a.roles.find((x) => x.role === 'dept' && live(x));
    if (PRESIDENT_UP.includes(route)) return true;
    if (route === '/maintain/goa/ELEC') return r.campus === 'goa' && r.scope === 'ELEC';
    if (route === '/maintain/goa/course/EEE%20F211') return r.campus === 'goa' && r.scope === 'ELEC';
    return false;
  }
  if (has(a, 'course')) return route === '/roles' || route === '/maintain/goa/course/EEE%20F211';
  return false;
}

const ROUTES = [...STUDENT, ...OWNER_ONLY, ...ADMIN_UP, ...PRESIDENT_UP, '/roles', '/maintain/goa/ELEC',
  '/maintain/goa/course/EEE%20F211', '/maintain/hyderabad/CS'];

// Accounts that land on degree setup, not Home, are covered by faculty/student_new specs.
const SKIP = new Set(['student_new', 'faculty']);

for (const a of ACCOUNTS.filter((x) => !SKIP.has(x.key))) {
  test.describe(`routes as ${a.key}`, () => {
    // Accounts without a degree land on setup, not Home: signInRaw, not signIn.
    test.beforeEach(async ({ page }) => { await signInSettled(page, a.key); });
    for (const route of ROUTES) {
      test(route, async ({ page }) => {
        // No degree on the account: every student page goes to the one-time degree setup first.
        test.skip(STUDENT.includes(route) && !a.discipline && !a.dataset, 'lands on degree setup');
        await goto(page, route);
        await page.waitForTimeout(400);
        const stayed = new URL(page.url()).pathname === decodeURI(route) || new URL(page.url()).pathname === route;
        expect(stayed, `${a.key} ${route}: ${stayed ? 'opened' : 'redirected to ' + new URL(page.url()).pathname}`).toBe(expected(a, route));
        await assertNoErrors(page);
      });
    }
  });
}
