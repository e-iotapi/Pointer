import { expect, test } from '@playwright/test';
import { assertNoErrors, goto, signIn, visitAndCheck } from './helpers.mjs';

// ELEC president on Goa (docs/topics/07_testing_and_tooling.md).
test.describe('president', () => {
  test.beforeEach(async ({ page }) => {
    await signIn(page, 'president');
  });

  const deptPages = [
    '/maintain/goa/ELEC',
    '/maintain/goa/ELEC/courses',
    '/maintain/goa/ELEC/professors',
    '/maintain/goa/ELEC/resources',
    '/maintain/goa/ELEC/reviews',
    '/maintain/goa/ELEC/succession',
  ];
  for (const route of deptPages) {
    test(`${route} loads with no errors`, async ({ page }) => {
      await visitAndCheck(page, route);
    });
  }

  // seed.mjs seedVolunteers: "Seed Volunteer" holds an open offer on EEE F332 (ELEC, Goa), the
  // president's scope; student_full's own EEE F311 offer is listed too. Flutter merges the offers into
  // one group label, so the Dismiss of Seed Volunteer's offer is picked by its order among the offers.
  test('dismissing the seeded open volunteer offer works', async ({ page }) => {
    await goto(page, '/admin/roster/volunteers');
    const offers = page.getByRole('group', { name: 'Seed Volunteer' }).last();
    await expect(offers).toBeVisible({ timeout: 15_000 });
    await expect(page.getByRole('button', { name: 'Volunteers · 2', exact: true })).toBeVisible();
    const label = await offers.evaluate((el) => el.getAttribute('aria-label') ?? el.innerText);
    const index = label.slice(0, label.indexOf('Seed Volunteer')).split('Offered ').length - 1;
    const dismiss = offers.getByRole('button', { name: 'Dismiss', exact: true });
    await expect(dismiss).toHaveCount(2);
    await dismiss.nth(index).click();
    await expect(page.getByRole('group', { name: 'Seed Volunteer' })).toHaveCount(0, { timeout: 10_000 });
    await expect(page.getByRole('button', { name: 'Dismiss', exact: true })).toHaveCount(1);
    await expect(page.getByRole('group', { name: 'Test Student' }).last(), "student_full's offer stays").toBeVisible();
    await assertNoErrors(page);
  });

  test('/admin/people loads for presidents (appoint CRs), /admin/owners redirects home', async ({ page }) => {
    await visitAndCheck(page, '/admin/people');
    await goto(page, '/admin/owners');
    await expect(page).toHaveURL(/\/home(\?.*)?$/);
  });
});
