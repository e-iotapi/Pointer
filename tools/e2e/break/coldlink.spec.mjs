// BRK-010 (withdrawn: the first version raced the sign-in). Kept as a regression check: a role page opened by URL right after sign-in (no waiting for roles) must open for the holder.
import { expect, test } from '@playwright/test';
import { goto, signInRaw } from '../specs/helpers.mjs';

const CASES = [
  ['admin', '/admin'], ['admin', '/admin/people'], ['admin', '/roles'],
  ['president', '/maintain/goa/ELEC'], ['president', '/admin'], ['president', '/roles'],
  ['cr', '/maintain/goa/course/EEE%20F211'], ['owner', '/admin'], ['owner', '/campus'],
];
for (const [key, route] of CASES) {
  test(`${key} ${route} straight after sign-in`, async ({ page }) => {
    await signInRaw(page, key);
    // `settled` returns at load (staging has no progressbar nodes): wait for the ?as= sign-in to finish, i.e. Home reached.
    await page.waitForURL((u) => !u.search.includes('as='), { timeout: 60_000 });
    await goto(page, route); // no settling wait: this is the cold deep link
    await page.waitForTimeout(500);
    expect(new URL(page.url()).pathname, `${key} bounced from ${route}`).toBe(route);
  });
}
