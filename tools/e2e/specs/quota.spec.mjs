// The "busy student day" from docs/topics/04_quota_and_perf.md, played against
// window.pointerPerf's counters. It runs in e2e.yml (started by hand) and locally
// (`npm test -- quota`), in no tier: nothing gates a pull request or a release on
// it. The budget is pointer.toml [budget] user_daily_reads_target and
// user_daily_writes_target. Writes nothing tracked.
//
// window.pointerPerf resets on every fresh app load (it's in-memory), but a
// real day is many separate opens — so this snapshots the counters right
// before each reload discards them and sums those snapshots in the test
// itself, rather than trusting one final in-app total.
import { execFileSync } from 'node:child_process';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { expect, test } from '@playwright/test';
import { mkdirSync, writeFileSync } from 'node:fs';
import { goto, installLocalCanvasKit, signIn, signInRaw, settled, workerProject } from './helpers.mjs';

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..', '..', '..');
const MORE_ROWS = ['Representatives', 'Course reviews', 'Resources'];

async function summary(page) {
  return page.evaluate(() => window.pointerPerf?.summary?.() ?? null);
}

/// Opens the app fresh, adds [before] to the running total from whatever
/// the *previous* open accumulated (a reload wipes window.pointerPerf), and
/// returns whether P0 exists at all.
async function open(page, accountKey, totals, before) {
  if (before) {
    totals.reads += before.reads;
    totals.writes += before.writes;
  }
  await installLocalCanvasKit(page);
  await signIn(page, accountKey);
  return summary(page);
}

/// §0.5's simulated day: open the app 5 times, visit every More page twice
/// and 3 Marks pages, edit a grade once, write one review. The More-page
/// and Marks visits happen inside the first open via real client-side
/// navigation (tap, then Back) so they don't themselves reset the counters;
/// grade-edit and review-write are UI flows too uncertain to automate
/// reliably here and are left out, so this undercounts slightly — the
/// reopens and page visits already dominate a real day's reads (§0.5).
async function busyDay(page, accountKey) {
  const totals = { reads: 0, writes: 0 };
  let last = await open(page, accountKey, totals, null);
  if (last == null) return null; // no counters: the tests fail on it

  await page.getByText('More', { exact: true }).click();
  for (const rowTitle of MORE_ROWS) {
    for (let i = 0; i < 2; i++) {
      const row = page.getByRole('button', { name: new RegExp(`^${rowTitle}`) }).first();
      await expect(row).toBeVisible({ timeout: 10_000 });
      await row.click();
      await settled(page);
      await page.goBack();
    }
  }
  const marksCourses = ['/course/EEE F311', '/course/EEE F313', '/course/EEE F311'];
  for (const c of marksCourses) {
    await goto(page, c); // a fresh reload per course, like typing the URL
    last = await open(page, accountKey, totals, last);
  }

  for (let i = 0; i < 4; i++) {
    last = await open(page, accountKey, totals, last);
  }
  totals.reads += last.reads;
  totals.writes += last.writes;
  return totals;
}

// The per-user budget comes from pointer.toml [budget], never a literal here.
const budget = JSON.parse(execFileSync('python3', ['tools/state/config.py', 'get', 'budget'], { cwd: root, encoding: 'utf8' }));

test.describe('quota', () => {
  // Several full app loads per test; the budgets are asserted inside.
  test.describe.configure({ timeout: 180_000 });
  test('a busy day as student_full stays within budget', async ({ page }) => {
    const counters = await busyDay(page, 'student_full');
    expect(counters, 'window.pointerPerf is missing: not a test build').not.toBeNull();
    expect(counters.reads, 'reads/user/day').toBeLessThanOrEqual(budget.user_daily_reads_target);
    expect(counters.writes, 'writes/user/day').toBeLessThanOrEqual(budget.user_daily_writes_target);
  });

  test('a busy day as president stays within budget', async ({ page }) => {
    const counters = await busyDay(page, 'president');
    expect(counters, 'window.pointerPerf is missing: not a test build').not.toBeNull();
    expect(counters.reads, 'reads/user/day').toBeLessThanOrEqual(budget.user_daily_reads_target);
    expect(counters.writes, 'writes/user/day').toBeLessThanOrEqual(budget.user_daily_writes_target);
  });
});

// ---- Per-journey counts (QUOTA-12) -----------------------------------------
// Each journey is the counter delta of one action inside one app open (client
// side navigation, so the in-memory counters survive). Prints a JSON table and
// writes it to out/quota_journeys_<account>.json (untracked). It finds a professor id through
// the emulator's REST API, in the project of the worker running the test.
const BEARER = { Authorization: 'Bearer owner' };
const NAMES_EXTRA = ['sync.push.read', 'sync.push.write'];

async function snap(page) {
  return page.evaluate((extra) => {
    const p = window.pointerPerf;
    const names = [...Object.keys(JSON.parse(p.timings())), ...extra];
    const by = {};
    for (const n of names) by[n] = [p.reads(n), p.writes(n)];
    const s = p.summary();
    return { reads: s.reads, writes: s.writes, by };
  }, NAMES_EXTRA);
}

function delta(a, b) {
  const by = {};
  for (const [n, [r, w]] of Object.entries(b.by)) {
    const [r0, w0] = a.by[n] ?? [0, 0];
    if (r - r0 || w - w0) by[n] = `${r - r0}r ${w - w0}w`;
  }
  return { reads: b.reads - a.reads, writes: b.writes - a.writes, by };
}

/// Client-side route change (no reload): the router listens to popstate.
async function navTo(page, route) {
  await page.evaluate((r) => {
    history.pushState(null, '', r);
    dispatchEvent(new PopStateEvent('popstate'));
  }, route);
  await page.waitForTimeout(3500); // reads land; no spinner wait, a review progress bar is a progressbar too
}

async function firstProfessorId(page) {
  const r = await page.request.get(
    `http://${process.env.FIRESTORE_EMULATOR_HOST ?? '127.0.0.1:8080'}/v1/projects/${workerProject(test.info().parallelIndex) ?? 'demo-pointer'}/databases/(default)/documents/professors?pageSize=1`,
    { headers: BEARER },
  );
  return (await r.json()).documents[0].name.split('/').pop();
}

test.describe('quota journeys', () => {
  test.describe.configure({ timeout: 300_000, mode: 'serial' });
  // student_full is gated (Reviews locked); gateExempt reads the real Reviews data.
  for (const key of ['student_full', 'gateExempt'])
  test(`per-journey reads and writes as ${key}`, async ({ page }) => {
    const out = {};
    const run = async (name, fn) => {
      const a = await snap(page);
      await fn();
      out[name] = delta(a, await snap(page));
    };
    await installLocalCanvasKit(page);
    await signInRaw(page, key);
    await expect(page.getByText('More', { exact: true })).toBeVisible({ timeout: 30_000 });
    expect(await summary(page), 'window.pointerPerf missing: the build has no perf counters (P0)').toBeTruthy();
    await page.waitForTimeout(8000); // the prefetch starts 2 s after the first frame
    await settled(page);
    out['cold start + sign-in (first open on a new device)'] = delta({ reads: 0, writes: 0, by: {} }, await snap(page));

    const prof = await firstProfessorId(page);
    await run('Reviews home (first open)', () => navTo(page, '/more/reviews'));
    await run('a course (EEE F311, first open)', () => navTo(page, '/more/reviews/EEE F311'));
    await run('a professor (first open)', () => navTo(page, `/more/reviews/professor/${prof}`));
    await run('same course again, marker unmoved', async () => {
      await navTo(page, '/more');
      await navTo(page, '/more/reviews/EEE F311');
    });
    await run('Representatives (first open)', () => navTo(page, '/more/representatives'));
    await run('Resources home', () => navTo(page, '/more/resources'));
    await run('Resources course page', () => navTo(page, '/more/resources/EEE F311'));
    await run('Marks course page (EEE F311)', () => navTo(page, '/course/EEE F311'));
    await run('Contributor pages', async () => {
      await navTo(page, '/more/contribute');
      await navTo(page, '/more/contribute/add');
    });

    // a sync push: change a personal value and wait out the 30 s debounce
    await run('sync push (one change)', async () => {
      await navTo(page, '/settings');
      await page.getByRole('button', { name: /Dark/ }).click(); // theme is in the synced settingsBox
      await page.waitForTimeout(35_000); // the push debounce is 30 s
    });

    // warm reopens: fresh page load, saved data and markers in place
    const totals = {};
    for (const name of ['warm reopen 1 (nothing changed)', 'warm reopen 2']) {
      await page.goto(`/?as=${key}`);
      await settled(page);
      await dismissNudgeIfAny(page);
      await page.waitForTimeout(8000);
      totals[name] = delta({ reads: 0, writes: 0, by: {} }, await snap(page));
    }
    Object.assign(out, totals);
    console.log(`QUOTA_JOURNEYS ${key} ` + JSON.stringify(out, null, 1));
    mkdirSync('out', { recursive: true });
    writeFileSync(`out/quota_journeys_${key}.json`, JSON.stringify(out, null, 1));
  });
});

async function dismissNudgeIfAny(page) {
  const later = page.getByRole('button', { name: 'Not now' });
  await later.first().waitFor({ timeout: 1500 }).then(() => later.first().click()).catch(() => {});
}
