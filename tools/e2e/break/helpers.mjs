import { signInRaw } from '../specs/helpers.mjs';

/// Signs in with ?as=, then gives the roles time to load and be saved on the device: a deep link
/// opened before that goes Home (the role gates run on whatever has loaded).
export async function signInSettled(page, key) {
  await signInRaw(page, key);
  await page.getByText('More', { exact: true }).waitFor({ timeout: 15_000 }).catch(() => {}); // setup screens have none
  await page.waitForTimeout(4000);
}

// ---- live-update journeys (break/live.spec.mjs) ----------------------------------------------
// The app's text is only in the DOM once Flutter's accessibility placeholder is clicked, and a
// full page "load" never fires on staging, so these helpers wait on content instead.
export const enableText = async (p) => {
  await p.evaluate(() => document.querySelector('flt-semantics-placeholder')?.click());
  await p.waitForTimeout(1500);
};
export const bodyText = (p) => p.locator('body').innerText();

/// Opens [path] in a new context signed in as [key]; an owner without a campus does the one-time setup (Goa, 2023).
export async function openAsKey(browser, key, path, baseURL) {
  const context = await browser.newContext({ baseURL, viewport: { width: 900, height: 1100 } });
  const page = await context.newPage();
  await page.goto(`/?as=${key}`, { timeout: 90_000, waitUntil: 'commit' });
  await page.waitForTimeout(15_000);
  await gotoText(page, path);
  return { context, page };
}

export async function gotoText(page, path) {
  const load = async () => {
    await page.goto(path, { timeout: 90_000, waitUntil: 'commit' });
    await page.waitForTimeout(10_000);
    await enableText(page);
  };
  await load();
  if (page.url().includes('/setup/owner')) {
    await page.getByText('Goa', { exact: true }).click();
    await page.locator('input').first().fill('2023');
    await page.getByText('Continue', { exact: true }).click();
    await page.waitForTimeout(5000);
    await load();
  }
}

/// Polls [page]'s text until [pred] holds; returns the seconds it took, or null after [ms].
export async function secondsUntil(page, pred, ms = 40_000) {
  const t0 = Date.now();
  while (Date.now() - t0 < ms) {
    if (pred(await bodyText(page))) return (Date.now() - t0) / 1000;
    await page.waitForTimeout(1000);
  }
  return null;
}
