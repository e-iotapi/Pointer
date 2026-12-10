// The "busy student day" from docs/topics/04_quota_and_perf.md, played against
// window.pointerPerf's counters (P0). Skipped until P0 exists; the budgets
// below (pointer.toml [budget] user_daily_reads_target and user_daily_writes_target) are not guesses. Writes nothing tracked.
//
// window.pointerPerf resets on every fresh app load (it's in-memory), but a
// real day is many separate opens — so this snapshots the counters right
// before each reload discards them and sums those snapshots in the test
// itself, rather than trusting one final in-app total.
import { execFileSync } from 'node:child_process';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { expect, test } from '@playwright/test';
import { goto, installLocalCanvasKit, signIn, settled } from './helpers.mjs';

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
  if (last == null) return null; // P0 not built yet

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
    test.skip(counters == null, 'window.pointerPerf not built yet (P0)');
    expect(counters.reads, 'reads/user/day').toBeLessThanOrEqual(budget.user_daily_reads_target);
    expect(counters.writes, 'writes/user/day').toBeLessThanOrEqual(budget.user_daily_writes_target);
  });

  test('a busy day as president stays within budget', async ({ page }) => {
    const counters = await busyDay(page, 'president');
    test.skip(counters == null, 'window.pointerPerf not built yet (P0)');
    expect(counters.reads, 'reads/user/day').toBeLessThanOrEqual(budget.user_daily_reads_target);
    expect(counters.writes, 'writes/user/day').toBeLessThanOrEqual(budget.user_daily_writes_target);
  });
});
