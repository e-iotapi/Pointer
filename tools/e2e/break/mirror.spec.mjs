// Break test 5b: the prod-mirror people on staging (test_env/accounts.json "mirror"). Their roles
// are Builder's list: owner, goa admin, dubai BIOT president, dubai ME secretary, dubai BIO F241 CR,
// contributor, custom, an expired holder and a plain student per campus. Role pages only: these
// people may land on "Before you start" / "Your degree", which counts as signed in.
import { expect, test } from '@playwright/test';
import { assertNoErrors, goto, signInRaw } from '../specs/helpers.mjs';
import { signInSettled } from './helpers.mjs';

const OWNER_ONLY = ['/admin/owners', '/admin/publish', '/campus'];
const ADMIN_UP = ['/admin/people', '/admin/roles', '/admin/contact', '/admin/course-tools'];
const STAFF = ['/admin', '/admin/audit', '/admin/roster', '/admin/professors/merge'];
const PLACES = ['/maintain/dubai/BIOT', '/maintain/dubai/ME', '/maintain/dubai/course/BIO%20F241',
  '/maintain/goa/ELEC', '/maintain/pilani/ME'];
const ALL = [...OWNER_ONLY, ...ADMIN_UP, ...STAFF, ...PLACES];

const none = () => false;
// The mirror people are anonymised real holders and can hold several roles (mirror_cr is also an
// admin), so only what must hold for anyone is asserted: nobody but the owner opens owner pages;
// holders of nothing (students, contributor, expired) open no role page at all.
const notOwner = (r) => (OWNER_ONLY.includes(r) ? false : undefined);
const WHO = {
  mirror_owner: () => true,
  mirror_admin: notOwner, mirror_president: notOwner, mirror_secretary: notOwner, mirror_cr: notOwner, mirror_custom: notOwner,
  mirror_contributor: none, mirror_expired: none,
  mirror_student_goa: none, mirror_student_pilani: none, mirror_student_hyderabad: none, mirror_student_dubai: none,
};

for (const [key, want] of Object.entries(WHO)) {
  test.describe(`mirror ${key}`, () => {
    test.beforeEach(async ({ page }) => { await signInSettled(page, key);
      // The ?as= key is unknown to a build without it: the sign-in page stays, and every route "redirects".
      await expect(page.getByText('Continue with Google'), `?as=${key} did not sign in (staging build lacks the key?)`).toHaveCount(0);
    });
    for (const route of ALL.filter((r) => want(r) !== undefined)) { // undefined: roles unknown
      test(route, async ({ page }) => {
        const w = want(route);
        await goto(page, route);
        await page.waitForTimeout(500);
        const path = new URL(page.url()).pathname;
        if (path === '/welcome') return; // first-visit profile screen takes over; only known at run time
        expect(path === route || path === decodeURI(route), `${key} ${route} -> ${path}`).toBe(w);
        await assertNoErrors(page);
      });
    }
  });
}
