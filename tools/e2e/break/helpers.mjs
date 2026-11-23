import { signInRaw } from '../specs/helpers.mjs';

/// Signs in with ?as=, then gives the roles time to load and be saved on the device: a deep link
/// opened before that goes Home (the role gates run on whatever has loaded).
export async function signInSettled(page, key) {
  await signInRaw(page, key);
  await page.getByText('More', { exact: true }).waitFor({ timeout: 15_000 }).catch(() => {}); // setup screens have none
  await page.waitForTimeout(4000);
}
