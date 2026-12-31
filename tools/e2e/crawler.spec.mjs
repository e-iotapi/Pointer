// Auto-crawler (crawler.config.mjs): every route of test/app/route_contract.txt, as the personas
// contracts/flows.toml allows (lands on the route, real content, survives a hard reload, no console,
// page or first-party network errors) and as the personas it denies (sent away to /home).
// New routes and flows are picked up on their own; a :param with no value in route_params.json fails.
import { test, expect } from '@playwright/test';
import { bodyText, open, lookupId, parseViewports, withAs, waitReady, dismissNudge } from './browse.mjs';
import { expectedPath, loadContract, pathOf, resolveRoute, routeTable, unmappedParams } from './contract.mjs';
import { attachDiagnostics, attachReport, expectClean } from './specs/diagnostics.mjs';
import { ERROR_STRINGS, NOT_FOUND_STRINGS, installLocalCanvasKit } from './specs/helpers.mjs';

const MODE = process.env.CRAWL_MODE ?? 'full'; // readonly: one allowed + one denied persona per route
const only = (process.env.CRAWL_ROUTES ?? '*').split(',').map((s) => s.trim()).filter(Boolean);
const remote = Boolean(process.env.E2E_BASE_URL);

const pick = (list) => (MODE === 'readonly' ? list.slice(0, 1) : list);
const rows = routeTable().filter((r) => only.includes('*') || only.includes(r.route));

/// persona -> { allowed: [route], denied: [route] }
const plan = new Map();
const at = (p) => plan.get(p) ?? plan.set(p, { allowed: [], denied: [] }).get(p);
for (const r of rows) {
  for (const p of pick(r.personas)) at(p).allowed.push(r.route);
  for (const p of pick(r.denied)) at(p).denied.push(r.route);
}

test('every :param in the route contract has a seeded value', () => {
  expect(unmappedParams(loadContract())).toEqual([]);
  expect(rows.length, `CRAWL_ROUTES=${only.join(',')} matched no contract route`).toBeGreaterThan(0);
});

async function assertContent(page, label) {
  const text = await bodyText(page);
  expect(text.length, `${label}: no visible text`).toBeGreaterThan(0);
  expect(text, `${label}: signed-in session fell back to sign-in`).not.toContain('Continue with Google');
  for (const s of [...NOT_FOUND_STRINGS, ...ERROR_STRINGS]) expect(text, `${label}: shows "${s}"`).not.toContain(s);
}

async function reloadHard(page, persona) {
  if (/[?&]as=/.test(page.url())) await page.reload({ waitUntil: 'commit' });
  else await page.goto(withAs(pathOf(page.url()), persona), { waitUntil: 'commit' });
  const r = await waitReady(page);
  if (r.booted) await dismissNudge(page, 1200);
  return r;
}

for (const vp of parseViewports(process.env.CRAWL_VIEWPORTS ?? 'desktop,mobile')) {
  for (const [persona, { allowed, denied }] of plan) {
    test.describe(`${persona} @${vp.name}`, () => {
      // One worker per group, in order, sharing the signed-in page; groups spread over the workers.
      // Not 'serial': a failing route must not skip the rest of the group.
      test.describe.configure({ mode: 'default' });
      let context, page, diag;
      test.beforeAll(async ({ browser }) => {
        context = await browser.newContext({ viewport: { width: vp.width, height: vp.height } });
        page = await context.newPage();
        if (!remote) await installLocalCanvasKit(page);
        diag = attachDiagnostics(page);
        // Sign in at the root and let the roles load and be saved: a deep link opened earlier goes Home.
        const r = await open(page, '/', persona);
        expect(r.booted, `${persona}: the app never booted`).toBe(true);
        await page.waitForTimeout(4000);
      });
      test.afterAll(async () => context?.close());
      test.beforeEach(() => diag.reset());
      test.afterEach(async ({}, testInfo) => {
        if (testInfo.status !== testInfo.expectedStatus) {
          await attachReport(testInfo, diag);
          await testInfo.attach('screenshot', { body: await page.screenshot().catch(() => Buffer.alloc(0)), contentType: 'image/png' });
        }
      });

      for (const route of allowed) {
        test(`${route} opens, survives a reload, no errors`, async () => {
          const url = await resolveRoute(route, { persona, resolveQuery: lookupId });
          const want = expectedPath(url);
          const r = await open(page, url, persona);
          expect(r.booted, `${url}: loading screen never went away`).toBe(true);
          expect(r.stuck, `${url}: progress indicator still up after 15 s`).toBe(false);
          expect(pathOf(page.url()), `${url}: ended on ${page.url()}`).toBe(want);
          await assertContent(page, url);
          const rr = await reloadHard(page, persona);
          expect(rr.booted && !rr.stuck, `${url}: not ready after a hard reload`).toBe(true);
          expect(pathOf(page.url()), `${url} (reload): ended on ${page.url()}`).toBe(want);
          await assertContent(page, `${url} (reload)`);
          expectClean(diag, { where: url });
        });
      }

      for (const route of denied) {
        test(`${route} is denied: redirected to /home`, async () => {
          const url = await resolveRoute(route, { persona, resolveQuery: lookupId });
          const r = await open(page, url, persona);
          expect(r.booted, `${url}: loading screen never went away`).toBe(true);
          await expect.poll(() => pathOf(page.url()), { message: `${persona} stayed on ${url}`, timeout: 15_000 }).toBe('/home');
          await assertContent(page, `${url} -> /home`);
          expectClean(diag, { where: url });
        });
      }
    });
  }
}
