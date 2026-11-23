// BRK-010: a role page opened by URL right after sign-in (no waiting for roles) must open for the holder.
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
    await goto(page, route); // no settling wait: this is the cold deep link
    await page.waitForTimeout(500);
    expect(new URL(page.url()).pathname, `${key} bounced from ${route}`).toBe(decodeURI(route));
  });
}
