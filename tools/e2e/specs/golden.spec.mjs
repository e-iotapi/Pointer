// Six golden cross-stack journeys: the real app build, the Auth + Firestore emulators and the real
// firestore.rules. Each one interacts, asserts what the user sees, survives a hard reload, and ends
// with no console errors, page errors or failed first-party requests (specs/diagnostics.mjs).
import { attachDiagnostics, expect, expectClean, test } from './diagnostics.mjs';
import {
  assertNoErrors, goto, hardReload, setReviewGate, signIn, signInRaw, visitAndCheck,
} from './helpers.mjs';
import { crButton } from '../browse.mjs';

const navButton = (page, name) => page.getByRole('button', { name, exact: true }).first();

test.describe('golden journeys', () => {
  // first_login seed: no users/{uid} doc; the first push creates it only after setup.
  test('1. a new user gets the one-time setup, can pick a degree kind, and it is still there after a reload', async ({ page, diag }) => {
    await signInRaw(page, 'student_new');
    const heading = page.getByRole('heading', { name: /ONE-TIME SETUP/ });
    await expect(heading).toBeVisible({ timeout: 30_000 });
    const pick = page.getByRole('button', { name: 'Pick your degree', exact: true });
    await expect(pick).toBeDisabled(); // nothing chosen yet
    await page.getByRole('button', { name: 'Dual degree', exact: true }).click();
    await expect(page.getByRole('button', { name: /^DUAL DEGREE/ })).toBeVisible({ timeout: 10_000 });
    await page.getByRole('button', { name: 'Single degree', exact: true }).click();
    await expect(page.getByRole('button', { name: /^YOUR PROGRAMME/ })).toBeVisible({ timeout: 10_000 });
    await hardReload(page);
    await expect(heading).toBeVisible({ timeout: 30_000 });
    await expect(pick).toBeDisabled();
    await expect(page.getByText('Continue with Google')).toHaveCount(0);
    await assertNoErrors(page);
    expectClean(diag, { where: 'setup' });
  });

  test('2. Home tabs switch route and survive a reload', async ({ page, diag }) => {
    await signIn(page, 'student_full');
    for (const [label, path] of [['Expected', '/expected'], ['Compare', '/compare'], ['Offshoot', '/offshoot']]) {
      await navButton(page, label).click();
      await expect(page, `${label} tab`).toHaveURL(new RegExp(`${path}(\\?.*)?$`));
      await assertNoErrors(page);
    }
    await hardReload(page);
    await expect(page).toHaveURL(/\/offshoot(\?.*)?$/);
    await expect(navButton(page, 'Offshoot')).toBeVisible({ timeout: 30_000 });
    await navButton(page, 'Actual').click();
    await expect(page).toHaveURL(/\/home(\?.*)?$/);
    await assertNoErrors(page);
    expectClean(diag, { where: 'home tabs' });
  });

  // student_full's EEE F311 has its own Quiz 1/2, Midsem and Compre while the official scheme moved on
  // (seed.mjs), so Marks offers "Keep mine"; keeping them is a real write that must survive a reload.
  test('3. Marks for a current course: keep my scheme, reload', async ({ page, diag }) => {
    await signIn(page, 'student_full');
    await visitAndCheck(page, '/course/EEE F311', { reload: true });
    const secured = page.getByRole('button', { name: /^Secured so far 15 of 20/ });
    await expect(secured).toBeVisible({ timeout: 15_000 });
    await expect(page.getByRole('button', { name: /^Quiz 1, 7\.50 secured, 10 percent/ })).toBeVisible();
    const keep = page.getByRole('button', { name: 'Keep mine', exact: true });
    await expect(keep).toBeVisible();
    await keep.click();
    await expect(keep).toHaveCount(0, { timeout: 10_000 });
    await page.waitForTimeout(1500); // the sync push
    await hardReload(page);
    await expect(secured).toBeVisible({ timeout: 15_000 });
    await expect(keep, 'keeping my scheme survives a reload').toHaveCount(0);
    await assertNoErrors(page);
    expectClean(diag, { where: '/course/EEE F311' });
  });

  test.describe('4. reviews with the Goa gate off', () => {
    test.beforeEach(async ({ page }) => setReviewGate(page, false));
    test.afterEach(async ({ page }) => setReviewGate(page, true));

    test('a fresh review opens its form, takes typed text, and the page survives a reload', async ({ page, diag }) => {
      await signIn(page, 'student_full');
      await visitAndCheck(page, '/reviews/EEE F313', { reload: true });
      const start = page.getByRole('button', { name: 'Review EEE F313', exact: true });
      await expect(start).toBeVisible({ timeout: 15_000 });
      await start.click();
      await expect(page.getByRole('button', { name: '5 of 5 stars', exact: true })).toBeVisible({ timeout: 10_000 });
      const post = page.getByRole('button', { name: 'Post review', exact: true });
      await expect(post).toBeDisabled();
      await page.getByRole('button', { name: '4 of 5 stars', exact: true }).click();
      const text = 'Weekly quizzes, start early.';
      await page.getByRole('textbox', { name: /WHAT SHOULD THE NEXT BATCH KNOW/ }).click();
      await page.keyboard.type(text, { delay: 20 });
      // The counter in the field's label proves every character arrived.
      await expect(page.getByRole('textbox', { name: new RegExp(`${text.length} / 600`) })).toBeVisible({ timeout: 10_000 });
      await assertNoErrors(page);
      expectClean(diag, { where: '/reviews/EEE F313' });
    });
  });

  test('5. admin controls open and reload; a student is sent home from /admin/people', async ({ page, diag, browser }) => {
    await signIn(page, 'admin');
    for (const route of ['/admin', '/admin/notices', '/admin/roles']) await visitAndCheck(page, route, { reload: true });
    expectClean(diag, { where: 'admin' });

    const context = await browser.newContext();
    try {
      const student = await context.newPage();
      const sdiag = attachDiagnostics(student);
      await signIn(student, 'student_full');
      await goto(student, '/admin/people');
      await expect(student).toHaveURL(/\/home(\?.*)?$/, { timeout: 15_000 });
      await assertNoErrors(student);
      expectClean(sdiag, { where: 'student on /admin/people' });
    } finally {
      await context.close();
    }
  });

  // seed.mjs seedVolunteers leaves EEE F313 (student_full's current course, no CR) with no offer.
  test('6. volunteer for EEE F313, reload, withdraw, reload', async ({ page, diag }) => {
    await signIn(page, 'student_full');
    await goto(page, '/representatives');
    const state = async () => (await crButton(page, 'EEE F313'))?.name ?? null;
    await expect.poll(state, { timeout: 15_000 }).toBe('Volunteer');
    await (await crButton(page, 'EEE F313')).button.click();
    await expect.poll(state, { timeout: 10_000 }).toBe('Withdraw');
    await assertNoErrors(page);
    await page.waitForTimeout(1500); // the write lands
    await hardReload(page);
    await expect.poll(state, { message: 'the offer survives a reload', timeout: 15_000 }).toBe('Withdraw');
    await (await crButton(page, 'EEE F313')).button.click();
    await expect.poll(state, { timeout: 10_000 }).toBe('Volunteer');
    await page.waitForTimeout(1500);
    await hardReload(page);
    await expect.poll(state, { message: 'the withdrawal survives a reload', timeout: 15_000 }).toBe('Volunteer');
    await assertNoErrors(page);
    expectClean(diag, { where: '/representatives' });
  });
});
