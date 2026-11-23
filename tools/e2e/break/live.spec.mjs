// Break test 5c: live updates between two signed-in users on staging, in two browser contexts.
// What one user does must show on the other's open screen, with no reload and no sign-out, in ~25 s.
//   E2E_BASE_URL=https://pointer-staging.web.app npx playwright test -c break.config.mjs break/live.spec.mjs
// Every change is undone in the test (revoke the grant, restore the contact).
import { expect, test } from '@playwright/test';
import { bodyText, enableText, gotoText, openAsKey, secondsUntil } from './helpers.mjs';

const BASE = process.env.E2E_BASE_URL ?? 'http://127.0.0.1:5050';
const WITHIN = 25;
const ACTOR = process.env.LIVE_ACTOR ?? 'admin'; // 'owner' is a non-BITS address: see BRK-011
test.describe.configure({ mode: 'serial' });
test.setTimeout(600_000);

const GRANTEE = { key: 'student_dual', email: 'f20229995@goa', course: 'EEE F211' };

async function fillAddress(page, value) {
  for (let i = 0; i < 4 && !(await bodyText(page)).includes('uses Pointer'); i++) {
    await page.waitForTimeout(2000);
    await page.getByLabel('BITS student address').fill(value);
    await page.waitForTimeout(4000);
  }
}

/// Revokes the grant of [GRANTEE] from the owner's People list (a virtual list: scroll to the row).
async function revokeFirst(page) {
  await gotoText(page, '/admin/people');
  await page.mouse.move(450, 600);
  for (let i = 0; i < 80 && !(await page.getByText(new RegExp(GRANTEE.email)).count()); i++) {
    await page.mouse.wheel(0, 1500);
    await page.waitForTimeout(400);
  }
  await page.getByText(new RegExp(GRANTEE.email)).first().click();
  await page.waitForTimeout(3000);
  await page.getByRole('button', { name: /^Revoke/ }).first().click();
  await page.waitForTimeout(1500);
  await enableText(page);
  const confirm = page.getByRole('button', { name: /^Revoke$/ }); // a confirm dialog, if there is one
  if (await confirm.count()) await confirm.last().click();
  const at = Date.now();
  await page.waitForTimeout(2000);
  return at;
}

// A holder with no contact set is taken to the profile screen ("CR Goa EEE F211"), else Settings shows YOUR ROLES.
const shows = (t) => t.includes('YOUR ROLES') || t.includes(GRANTEE.course);

test('a CR grant reaches the grantee\'s open app, and so does the revocation', async ({ browser }) => {
  const b = await openAsKey(browser, GRANTEE.key, '/settings', BASE);
  const before = await bodyText(b.page);
  const o = await openAsKey(browser, ACTOR, '/admin/grant', BASE);
  if (shows(before)) { // a leftover grant from an earlier run: clear it first
    await revokeFirst(o.page);
    await gotoText(o.page, '/admin/grant');
    expect(await secondsUntil(b.page, (t) => !shows(t)), 'leftover grant cleared live').not.toBeNull();
  }

  await fillAddress(o.page, GRANTEE.email);
  await o.page.getByLabel(/course code/i).click();
  await o.page.keyboard.type(GRANTEE.course, { delay: 40 });
  await o.page.getByRole('button', { name: /^Grant — course manager/ }).click();
  const granted = await secondsUntil(b.page, shows);
  console.log(`grant reached the open app after ${granted}s`);

  // Poll the grantee from the moment the revoke is confirmed, not from when the owner's page finished.
  let goneAt = null;
  const watch = (async () => { while (!goneAt) { if (!shows(await bodyText(b.page))) goneAt = Date.now(); else await b.page.waitForTimeout(500); } })();
  const clicked = await revokeFirst(o.page);
  await Promise.race([watch, b.page.waitForTimeout(40_000)]);
  const revoked = goneAt ? Math.max(0, (goneAt - clicked) / 1000) : null;
  console.log(`revocation reached the open app after ${revoked}s`);
  goneAt ??= -1; // stops the watcher
  await b.context.close();
  await o.context.close();
  expect(granted, `BRK: appointment did not show live within ${WITHIN}s`).not.toBeNull();
  expect(granted).toBeLessThanOrEqual(WITHIN);
  expect(revoked, `BRK: revocation did not show live within ${WITHIN}s`).not.toBeNull();
  expect(revoked).toBeLessThanOrEqual(WITHIN);
});

test('the public contact edited by the actor reaches Pilani and Goa students on the Representatives screen', async ({ browser }) => {
  const watchers = [
    await openAsKey(browser, 'mirror_student_pilani', '/more/representatives', BASE),
    await openAsKey(browser, 'student_full', '/more/representatives', BASE),
  ];
  const o = await openAsKey(browser, ACTOR, '/admin/contact', BASE);
  // The "Name on the button" field sits at the top of the form (viewport 900 x 1100); its label node does not take focus.
  const original = /Message (.+?)(?: On | By |$)/m.exec(await bodyText(watchers[1].page))?.[1];
  const restore = original && original.length < 40 ? original : 'Arjun Wagle';
  const name = `Live Check ${Date.now() % 100000}`;
  const edit = async (v) => {
    await o.page.mouse.click(450, 197);
    await o.page.keyboard.press('Control+A');
    await o.page.keyboard.type(v, { delay: 30 });
    // The form opens on Phone whatever is stored (BRK-013): choose the stored method (WhatsApp) so the edit changes only the name.
    await o.page.getByRole('button', { name: 'WhatsApp' }).click();
    await o.page.getByRole('button', { name: /^Save/ }).click();
    await o.page.waitForTimeout(3000);
  };
  let seen;
  try {
    await edit(name);
    seen = await Promise.all(watchers.map((w) => secondsUntil(w.page, (t) => t.includes(name))));
    console.log(`contact edit reached [pilani, goa] after ${seen}s`);
  } finally {
    await edit(restore);
    await o.page.waitForTimeout(3000);
  }
  for (const w of watchers) await w.context.close();
  await o.context.close();
  expect(seen[0], `BRK: Pilani student's open screen did not update within ${WITHIN}s`).not.toBeNull();
  expect(seen[1], `BRK: Goa student's open screen did not update within ${WITHIN}s`).not.toBeNull();
  for (const s of seen) expect(s).toBeLessThanOrEqual(WITHIN);
});
