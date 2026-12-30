// Shared helpers for the T6 specs.
import { readFile } from 'node:fs/promises';
import { readFileSync } from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { expect, test } from '@playwright/test';

/// Parallel workers (E2E_WORKERS, default 2). With more than one, worker n
/// reads emulator project demo-e2e-<n> (seeded by global_setup.mjs); the app
/// takes it from window.pointerEmulatorProject (lib/main.dart).
export const E2E_WORKERS = Number(process.env.E2E_WORKERS ?? 2);
export const workerProject = (n) => (E2E_WORKERS > 1 ? `demo-e2e-${n}` : null);

const BUILD_WEB = path.resolve(
  path.dirname(fileURLToPath(import.meta.url)),
  '..',
  '..',
  '..',
  'build',
  'web',
);

/// CanvasKit normally loads from Google's CDN; a sandboxed CI runner with no
/// egress to it (or a slow one) would make every spec time out on "Loading"
/// before the app ever renders. Serve it from the build's own bundled copy
/// instead, so the specs need no internet access at all.
export async function installLocalCanvasKit(page) {
  const project = workerProject(test.info().parallelIndex);
  if (project) await page.addInitScript((p) => { window.pointerEmulatorProject = p; }, project);
  await page.route('https://www.gstatic.com/flutter-canvaskit/**', async (route) => {
    const url = new URL(route.request().url());
    const rest = url.pathname.split('/').filter(Boolean).slice(2).join('/');
    try {
      const body = await readFile(path.join(BUILD_WEB, 'canvaskit', rest));
      const contentType = rest.endsWith('.wasm')
        ? 'application/wasm'
        : 'application/javascript';
      await route.fulfill({ status: 200, contentType, body });
    } catch {
      await route.continue();
    }
  });
}

/// Waits until the app has nothing loading: the page has loaded and no
/// progress indicator is on screen. networkidle never comes, because the
/// Firestore SDK keeps its channel open.
export async function settled(page) {
  await page.waitForLoadState('load');
  await page.waitForTimeout(50); // let a tap's route push its first frame
  await page.waitForFunction(
    () => !document.querySelector('[role="progressbar"]'),
    null,
    { timeout: 20_000, polling: 50 },
  );
}

/// The contributor nudge ("Become a Contributor…") covers the page once per
/// open; dismiss it if it shows, never fail if it does not.
export async function dismissNudge(page, ms = 1500) {
  const later = page.getByRole('button', { name: 'Not now' });
  await later.first().waitFor({ timeout: ms }).then(() => later.first().click()).catch(() => {});
}

/// Signs in as [key] from test_env/accounts.json via the ?as= test hook
/// (T1), without waiting for any particular screen — for accounts that
/// land on degree setup rather than Home (student_new, faculty).
export async function signInRaw(page, key) {
  await installLocalCanvasKit(page);
  page.pointerAs = key; // goto() signs in again: emulator builds forget the session on every load
  await page.goto(`/?as=${key}`);
  await settled(page);
}

/// Signs in as [key] and waits for the home page's bottom nav to render.
export async function signIn(page, key) {
  await signInRaw(page, key);
  await expect(page.getByText('More', { exact: true })).toBeVisible({ timeout: 30_000 });
  await dismissNudge(page);
}

export const ERROR_STRINGS = ['That did not work', 'Not allowed', 'No connection'];
/// NotFoundPage (lib/shared/widgets/not_found_page.dart) and the generic 404 wording.
export const NOT_FOUND_STRINGS = ["This page doesn't exist", 'Page not found'];

/// Fails if any of home_page.dart's problem() strings are visible anywhere
/// on the page.
export async function assertNoErrors(page) {
  const body = await page.locator('body').innerText();
  for (const s of ERROR_STRINGS) {
    expect(body, `found error text "${s}"`).not.toContain(s);
  }
}

/// A fresh load of [route]. Emulator builds drop the saved sign-in on every
/// load (beforeFirebase in lib/core/env/app_env.dart), so the account from
/// signIn() comes along as ?as=.
export async function goto(page, route) {
  if (page.pointerAs && !/[?&]as=/.test(route)) route += `${route.includes('?') ? '&' : '?'}as=${page.pointerAs}`;
  await page.goto(route);
  await settled(page);
  await dismissNudge(page);
}

/// A full page reload. Emulator builds forget the session on every load, so when the router has
/// dropped ?as= from the address it is put back (still one full document load).
export async function hardReload(page) {
  const url = page.url();
  if (page.pointerAs && !/[?&]as=/.test(url)) await page.goto(`${url}${url.includes('?') ? '&' : '?'}as=${page.pointerAs}`);
  else await page.reload();
  await settled(page);
  await page.waitForTimeout(500);
  await dismissNudge(page, 1000);
}

/// The page shows real content: some text, not the sign-in screen when signed in, not NotFoundPage,
/// no problem() strings, and [expectedHeading] when given.
async function assertContent(page, route, expectedHeading) {
  const body = await page.locator('body').innerText();
  expect(body.trim().length, `"${route}" rendered no visible text`).toBeGreaterThan(0);
  // The sign-in screen has text and no errors too: a lost session must not pass.
  if (page.pointerAs) expect(body, `"${route}" shows the sign-in screen`).not.toContain('Continue with Google');
  for (const s of NOT_FOUND_STRINGS) expect(body, `"${route}" shows the not-found page`).not.toContain(s);
  await assertNoErrors(page);
  if (expectedHeading) {
    const h = typeof expectedHeading === 'string' ? page.getByText(expectedHeading, { exact: false }) : page.getByText(expectedHeading);
    await expect(h.first(), `"${route}" heading`).toBeVisible({ timeout: 10_000 });
  }
}

/// The final URL is where [route] should land: [expectedUrl] (RegExp or path), else [route]'s own
/// path after the app's known rewrites (contracts/flows.toml redirects). Query (?as=) is ignored.
async function assertUrl(page, route, expectedUrl) {
  const { expectedPath, pathOf } = await import('../contract.mjs');
  const want = expectedUrl ?? expectedPath(pathOf(route));
  const got = pathOf(page.url());
  if (want instanceof RegExp) expect(page.url(), `"${route}" ended on ${page.url()}`).toMatch(want);
  else expect(got, `"${route}" ended on ${page.url()} (a redirect away?)`).toBe(want);
}

/// Visits [route] and checks it rendered something real, with no error text (closes TOOL-16):
/// the URL must stay on the route (unless [allowRedirect]), [expectedHeading] must show, and with
/// [reload] the page must survive a hard reload. [diag] (attachDiagnostics, or the fixture's
/// page.pointerDiag) must record no console errors, page errors or failed first-party requests.
export async function visitAndCheck(page, route, opts = {}) {
  const { expectedUrl, expectedHeading, reload = false, allowRedirect = false } = opts;
  const diag = opts.diag ?? page.pointerDiag ?? null;
  await goto(page, route);
  await page.waitForTimeout(500); // Flutter's post-navigate frame settles
  await dismissNudge(page, 1000); // the nudge can come after the page's own data
  if (!allowRedirect) await assertUrl(page, route, expectedUrl);
  await assertContent(page, route, expectedHeading);
  if (reload) {
    await hardReload(page);
    if (!allowRedirect) await assertUrl(page, route, expectedUrl);
    await assertContent(page, `${route} (after reload)`, expectedHeading);
  }
  if (diag) {
    const { expectClean } = await import('./diagnostics.mjs');
    expectClean(diag, { where: route });
  }
}

export function loadExpected(dataset) {
  const file = path.join(
    path.dirname(fileURLToPath(import.meta.url)),
    '..',
    '..',
    'test_env',
    'out',
    `${dataset}.expected.json`,
  );
  return JSON.parse(readFileSync(file, 'utf8'));
}

// ---- Live-update suite (specs/live, `npm run live`) ------------------------------------------------------
// Shared by the live specs: where things are (local emulators or staging), tokens, the live socket, and
// the few Firestore writes the specs make as "another user".

export const MODE = process.env.LIVE_MODE ?? 'local';
export const LOCAL = MODE === 'local';
const ACCOUNTS = JSON.parse(readFileSync(new URL('../../../test_env/accounts.json', import.meta.url), 'utf8'));
export const email = (key) => ACCOUNTS.accounts.find((a) => a.key === key).email;
export const PASSWORD = process.env.STAGING_PASSWORD ?? ACCOUNTS.password;

export const CFG = LOCAL
  ? {
      app: 'http://127.0.0.1:5050',
      worker: 'http://127.0.0.1:8793',
      auth: 'http://127.0.0.1:9099/identitytoolkit.googleapis.com',
      fs: 'http://127.0.0.1:8085',
      project: 'demo-pointer',
      apiKey: 'x',
    }
  : {
      app: 'https://pointer-staging.web.app',
      worker: process.env.LIVE_WORKER_URL ?? 'https://pointer-heads-staging.siddhu-cms.workers.dev',
      auth: 'https://identitytoolkit.googleapis.com',
      fs: 'https://firestore.googleapis.com',
      project: 'pointer-staging',
      apiKey: 'AIzaSyD5aVnFDmzOQKjnuumyArZxFornqqrKHww', // lib/firebase_options_staging.dart (a public web key)
    };
export const WS = CFG.worker.replace(/^http/, 'ws');
// The origin the Worker's CORS list knows: the app's own.
export const ORIGIN = CFG.app;

export async function idToken(key) {
  const res = await fetch(`${CFG.auth}/v1/accounts:signInWithPassword?key=${CFG.apiKey}`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ email: email(key), password: PASSWORD, returnSecureToken: true }),
  });
  if (!res.ok) throw new Error(`sign-in ${key}: ${res.status} ${await res.text()}`);
  return (await res.json()).idToken;
}

export const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

/** A live socket as the app opens it; frames are collected with arrival times. */
export function openLive(campus, token, { open = true } = {}) {
  const frames = [];
  const ws = new WebSocket(`${WS}/live/${campus}`, token ? ['pointer', token] : ['pointer']);
  const t0 = Date.now();
  const s = {
    ws,
    frames,
    closed: false,
    opened: new Promise((res, rej) => {
      ws.onopen = () => res(true);
      ws.onerror = () => rej(new Error('socket error / refused'));
    }),
    send: (o) => ws.send(JSON.stringify(o)),
    close: () => ws.close(),
    /** Resolves with the first frame (already received or later) matching [pred]; null on timeout. */
    async waitFor(pred, ms = 8000, from = 0) {
      const end = Date.now() + ms;
      while (Date.now() < end) {
        const f = frames.slice(from).find(pred);
        if (f) return f;
        await sleep(100);
      }
      return null;
    },
  };
  ws.onmessage = (e) => frames.push({ ...JSON.parse(e.data), at: Date.now() - t0 });
  ws.onclose = () => (s.closed = true);
  return s;
}

// ---- Firestore as "another user" -------------------------------------------------------------------------
// Local: the emulator's `owner` bearer bypasses the rules. Staging: the test owner's real ID token, so only
// what the rules allow (a head marker bump is allowed to any signed-in user).
let ownerAuth;
async function bearer() {
  if (LOCAL) return 'owner';
  return (ownerAuth ??= await idToken('owner'));
}
const doc = (p) => `projects/${CFG.project}/databases/(default)/documents/${p}`;

export async function commit(writes) {
  const res = await fetch(`${CFG.fs}/v1/${doc('')}:commit`.replace('documents/:commit', 'documents:commit'), {
    method: 'POST',
    headers: { Authorization: `Bearer ${await bearer()}`, 'Content-Type': 'application/json' },
    body: JSON.stringify({ writes }),
  });
  if (!res.ok) throw new Error(`commit ${res.status}: ${await res.text()}`);
}

/** Moves marker [path] on [campuses]' heads, as bumpPath/bumpPathOnAllHeads do. */
export const bumpHeads = (campuses, path) =>
  commit(
    campuses.map((c) => ({
      transform: {
        document: doc(`heads/${c}`),
        fieldTransforms: [{ fieldPath: `v.\`${path}\``, increment: { integerValue: '1' } }],
      },
    })),
  );

export async function readHead(campus) {
  const res = await fetch(`${CFG.fs}/v1/${doc(`heads/${campus}`)}`, { headers: { Authorization: `Bearer ${await bearer()}` } });
  const f = (await res.json()).fields?.v?.mapValue?.fields ?? {};
  return Object.fromEntries(Object.entries(f).map(([k, v]) => [k, Number(v.integerValue ?? 0)]));
}

export const str = (s) => ({ stringValue: s });
export const setFields = (path, fields) =>
  commit([{ update: { name: doc(path), fields }, updateMask: { fieldPaths: Object.keys(fields) } }]);
export const docName = doc;

/** First document of [coll] where [field] == [value], as {fields}. */
export async function firstWhere(coll, field, value) {
  const res = await fetch(`${CFG.fs}/v1/${doc('')}:runQuery`.replace('documents/:runQuery', 'documents:runQuery'), {
    method: 'POST',
    headers: { Authorization: `Bearer ${await bearer()}`, 'Content-Type': 'application/json' },
    body: JSON.stringify({ structuredQuery: { from: [{ collectionId: coll }], where: { fieldFilter: { field: { fieldPath: field }, op: 'EQUAL', value: str(value) } }, limit: 1 } }),
  });
  return (await res.json()).find((r) => r.document)?.document;
}

/** Creates [path] with [fields] (replacing any). */
export const putDoc = (path, fields) => commit([{ update: { name: doc(path), fields } }]);

/** Opens [route] signed in as [key] in its own browser context (the emulator build forgets sessions, so ?as= rides every load). [beforeLoad](page) runs before the first load. */
export async function openAs(browser, key, route, ready, beforeLoad) {
  const context = await browser.newContext({ baseURL: CFG.app });
  const page = await context.newPage();
  page.on('pageerror', (e) => console.log(`[${key}] pageerror`, e.message));
  if (process.env.LIVE_DEBUG) page.on('console', (m) => console.log(`[${key}] console`, m.text().slice(0, 300)));
  page.on('websocket', (w) => process.env.LIVE_DEBUG && (console.log(`[${key}] ws`, w.url()), w.on('framereceived', (f) => console.log(`[${key}] ws<-`, String(f.payload).slice(0, 200)))));
  await installLocalCanvasKit(page);
  beforeLoad?.(page); // listeners that must see the sockets the app opens while loading
  // semantics=1: only the emulator build has the semantics tree on by default (staging keeps it off, owner 2026-10-04).
  await page.goto(`${route}?as=${key}&semantics=1`);
  const later = page.getByRole('button', { name: 'Not now' }); // the contributor nudge, shown once per open
  await later.first().waitFor({ timeout: 8000 }).then(() => later.first().click()).catch(() => {});
  await ready(page).waitFor({ timeout: 60_000 });
  return { context, page };
}

/** Increments a number field on a document (as the stores' version docs do). */
export const increment = (path, field) =>
  commit([{ transform: { document: doc(path), fieldTransforms: [{ fieldPath: field, increment: { integerValue: '1' } }] } }]);

/// Turns the seeded Goa review gate on or off in this worker's emulator project (owner bearer bypasses
/// the rules), as student_full.spec.mjs does for its review tests.
export async function setReviewGate(page, on) {
  const project = workerProject(test.info().parallelIndex) ?? 'demo-pointer';
  const host = process.env.FIRESTORE_EMULATOR_HOST ?? '127.0.0.1:8085';
  const res = await page.request.patch(
    `http://${host}/v1/projects/${project}/databases/(default)/documents/reviewGate/goa?updateMask.fieldPaths=on`,
    { headers: { Authorization: 'Bearer owner' }, data: { fields: { on: { booleanValue: on } } } },
  );
  expect(res.ok(), `reviewGate/goa on=${on}: HTTP ${res.status()}`).toBe(true);
}
