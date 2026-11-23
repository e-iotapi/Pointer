// Break test 5b: the prod-mirror people on staging (test_env/accounts.json "mirror"). Their roles
// are Builder's list: owner, goa admin, dubai BIOT president, dubai ME secretary, dubai BIO F241 CR,
// contributor, custom, an expired holder and a plain student per campus. Role pages only: these
// people may land on "Before you start" / "Your degree", which counts as signed in.
import { expect, test } from '@playwright/test';
import { assertNoErrors, goto, signInRaw } from '../specs/helpers.mjs';

const OWNER_ONLY = ['/admin/owners', '/admin/publish', '/campus'];
const ADMIN_UP = ['/admin/people', '/admin/roles', '/admin/contact', '/admin/course-tools'];
const STAFF = ['/admin', '/admin/audit', '/admin/roster', '/admin/professors/merge'];
const PLACES = ['/maintain/dubai/BIOT', '/maintain/dubai/ME', '/maintain/dubai/course/BIO%20F241',
  '/maintain/goa/ELEC', '/maintain/pilani/ME'];
const ALL = [...OWNER_ONLY, ...ADMIN_UP, ...STAFF, ...PLACES];

const none = () => false;
const WHO = {
  mirror_owner: () => true,
  // Admin acts on its own campus (goa) for campus data (Decision 11) and every campus for people/config.
  mirror_admin: (r) => !OWNER_ONLY.includes(r) && !(r.startsWith('/maintain/') && !r.startsWith('/maintain/goa/')),
  mirror_president: (r) => STAFF.includes(r) && r !== '/admin/professors/merge' ? true : r === '/admin/professors/merge' || r === '/maintain/dubai/BIOT',
  mirror_secretary: (r) => STAFF.includes(r) || r === '/maintain/dubai/ME',
  mirror_cr: (r) => r === '/maintain/dubai/course/BIO%20F241',
  mirror_contributor: none,
  mirror_expired: none,
  mirror_student_goa: none, mirror_student_pilani: none, mirror_student_hyderabad: none, mirror_student_dubai: none,
  // mirror_custom: reach depends on the custom role; only "never opens owner pages" is asserted.
  mirror_custom: (r) => (OWNER_ONLY.includes(r) ? false : undefined),
};

for (const [key, want] of Object.entries(WHO)) {
  test.describe(`mirror ${key}`, () => {
    test.beforeEach(async ({ page }) => { await signInRaw(page, key);
      // The ?as= key is unknown to a build without it: the sign-in page stays, and every route "redirects".
      await expect(page.getByText('Continue with Google'), `?as=${key} did not sign in (staging build lacks the key?)`).toHaveCount(0);
    });
    for (const route of ALL) {
      test(route, async ({ page }) => {
        const w = want(route);
        test.skip(w === undefined, 'depends on the custom role');
        await goto(page, route);
        await page.waitForTimeout(500);
        const path = new URL(page.url()).pathname;
        expect(path === route || path === decodeURI(route), `${key} ${route} -> ${path}`).toBe(w);
        await assertNoErrors(page);
      });
    }
  });
}
