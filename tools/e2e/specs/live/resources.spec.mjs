// QA-21 through the real UI: A (a department president) adds, edits and removes a department link in the app;
// B (a student with the ELEC list open) must see each change without navigating or reloading. No admin write,
// no hand-made head bump and no hand-sent poke: A's own write, bump and poke carry it, so a bug in the app's
// writer path, the Worker or the reader path fails here. Runs on local emulators and on staging.
import { test, expect } from '@playwright/test';
import { openAs, sleep } from '../helpers.mjs';

// Shared data arrives 1.5 s after a poke, or up to 20 s when that campus's hub read a head a moment ago
// (its read gap, which protects the Spark quota); 30 s covers both.
const WITHIN = 30_000;

test('QA-21: a resource link added, edited and removed in the app shows on another student\'s open list', async ({ browser }) => {
  test.setTimeout(240_000);
  const n = Date.now();
  const title = `QA21 ${n}`;
  const edited = `${title} edited`;
  const frames = { aSent: [], bGot: [] };
  const tap = (arr, ev) => (page) => page.on('websocket', (ws) => ws.on(ev, (f) => {
    try { const j = JSON.parse(String(f.payload)); arr.push({ t: j.t, path: j.path }); } catch { /* not JSON */ }
  }));

  // B's list is loaded when it shows a link, or the empty note (staging's ELEC list may have none).
  const empty = 'No department links yet.';
  const listed = (p) => p.getByRole('button', { name: 'More options for this link' }).or(p.getByText(empty)).or(p.getByLabel(empty)).first();
  const b = await openAs(browser, 'student_full', '/more/resources/A3', listed, tap(frames.bGot, 'framereceived'));
  const A = await openAs(browser, 'president', '/maintain/goa/ELEC/resources', (p) => p.getByRole('button', { name: 'Add a link' }), tap(frames.aSent, 'framesent'));
  // A row is a semantics group labelled "<title>\n<host> · added by ..."; matching up to the newline is an exact title.
  const rowOf = (page, t) => page.locator(`xpath=//flt-semantics[starts-with(@aria-label, "${t}\n")]`);
  const seen = (t) => rowOf(b.page, t);
  // Flutter attaches its editing element on focus; on a slower host the first keys can be lost
  // (staging dropped the "h" of https), and fill() alone can leave the box empty. Retype until it holds the text.
  const typeInto = (box, text) => expect(async () => {
    await box.click();
    await box.press('ControlOrMeta+a');
    await box.page().keyboard.type(text);
    await expect(box).toHaveValue(text, { timeout: 2000 });
  }).toPass({ timeout: 20_000 });
  // The contributor nudge can open over B's list at any load; it is not what is under test.
  const clearNudge = () => b.page.getByRole('button', { name: 'Not now' }).first().click({ timeout: 500 }).catch(() => {});
  const waitB = async (step, what, check, t0) => {
    const ok = async () => { await clearNudge(); return check(); };
    try {
      await expect.poll(ok, { timeout: WITHIN, message: `B ${what} without navigating` }).toBe(true);
    } catch (e) {
      // A plain reload tells a push problem from a reader-cache problem.
      await b.page.reload();
      await clearNudge();
      const after = await expect.poll(ok, { timeout: WITHIN }).toBe(true).then(() => 'seen', () => 'not-seen');
      console.log(`QA21 ${step} after-reload=${after}`);
      console.log('QA21 frames A sent', JSON.stringify(frames.aSent), 'B got', JSON.stringify(frames.bGot));
      throw e;
    }
    return Date.now() - t0;
  };

  try {
    await test.step('add', async () => {
      await A.page.getByRole('button', { name: 'Add a link' }).click();
      await typeInto(A.page.getByRole('textbox', { name: 'Name' }), title);
      await typeInto(A.page.getByRole('textbox', { name: 'Link' }), `https://example.com/qa21-${n}`);
      await A.page.getByRole('button', { name: 'Save' }).click();
      // A's own save must finish (the sheet closes) before B is blamed.
      await expect(A.page.getByRole('button', { name: 'Save' }), 'A saved the link').toBeHidden({ timeout: 15_000 });
      const t0 = Date.now();
      const ms = await waitB('add', 'sees the new link', async () => (await seen(title).count()) > 0, t0);
      console.log(`QA21 add ms=${ms}`);
    });

    await test.step('edit', async () => {
      await rowOf(A.page, title).first().click();
      const name = A.page.getByRole('textbox', { name: 'Name' });
      await typeInto(name, edited);
      await A.page.getByRole('button', { name: 'Save' }).click();
      // A's own save must finish (the sheet closes) before B is blamed.
      await expect(A.page.getByRole('button', { name: 'Save' }), 'A saved the link').toBeHidden({ timeout: 15_000 });
      const t0 = Date.now();
      const ms = await waitB('edit', 'sees the new title', async () => (await seen(edited).count()) > 0, t0);
      console.log(`QA21 edit ms=${ms}`);
    });

    await test.step('remove', async () => {
      await removeViaUi(A.page, rowOf(A.page, edited));
      const t0 = Date.now();
      const ms = await waitB('remove', 'no longer sees the link', async () => (await seen(edited).count()) === 0, t0);
      console.log(`QA21 remove ms=${ms}`);
    });
  } finally {
    // Leave no link behind, through A's UI (the local emulators are thrown away anyway).
    for (const t of [edited, title]) {
      const row = rowOf(A.page, t);
      if (await row.count().catch(() => 0)) await removeViaUi(A.page, row).catch(() => {});
    }
    await A.context.close();
    await b.context.close();
  }
});

// The Remove button on the same line as the row's title (the list has other rows, each with its own).
async function removeViaUi(page, row) {
  const at = await row.first().boundingBox();
  for (const btn of await page.getByRole('button', { name: 'Remove' }).all()) {
    const bb = await btn.boundingBox();
    if (bb && bb.y < at.y + at.height + 20 && bb.y + bb.height > at.y - 20) { await btn.click(); await sleep(500); return; }
  }
  throw new Error('no Remove button beside the row');
}
