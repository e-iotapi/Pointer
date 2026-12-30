// Page plumbing shared by the crawler and the sentinel, for local builds and staging alike. Staging never
// fires a full "load" (the Firestore channel stays open), so readiness is judged from the page itself:
// the HTML loading screen is gone, the app has visible text and no progress indicator is left.

export const VIEWPORTS = { desktop: { width: 1280, height: 800 }, mobile: { width: 390, height: 844 } };

/// CRAWL_VIEWPORTS-style list ("desktop,mobile" or "1024x768") -> [{ name, width, height }].
export function parseViewports(spec = 'desktop,mobile') {
  return spec.split(',').map((s) => s.trim()).filter(Boolean).map((s) => {
    if (VIEWPORTS[s]) return { name: s, ...VIEWPORTS[s] };
    const m = s.match(/^(\d+)x(\d+)$/);
    if (!m) throw new Error(`viewport "${s}": use desktop, mobile or <w>x<h>`);
    return { name: s, width: Number(m[1]), height: Number(m[2]) };
  });
}

/// [route] with ?as=<persona>&semantics=1 (semantics: staging keeps the tree off unless asked).
export function withAs(route, persona) {
  const u = new URL(route, 'http://x');
  if (persona) u.searchParams.set('as', persona);
  u.searchParams.set('semantics', '1');
  return `${u.pathname}${u.search}`;
}

/// Waits for the app to be ready. Returns { ms, stuck } where stuck means a progress indicator was still
/// up after [spinnerMs] (BLANK_OR_STUCK), and booted=false means the loading screen never went away.
export async function waitReady(page, { bootMs = 45_000, spinnerMs = 15_000 } = {}) {
  const t0 = Date.now();
  try {
    await page.waitForFunction(() => {
      const l = document.getElementById('ptr-loading');
      return (!l || l.style.visibility === 'hidden') && (document.body?.innerText ?? '').trim().length > 0;
    }, null, { timeout: bootMs, polling: 100 });
  } catch {
    return { ms: Date.now() - t0, stuck: false, booted: false };
  }
  const stuck = await page.waitForFunction(() => !document.querySelector('[role="progressbar"]'), null, { timeout: spinnerMs, polling: 100 })
    .then(() => false, () => true);
  await page.waitForTimeout(300); // the frame after the last load
  return { ms: Date.now() - t0, stuck, booted: true };
}

export const bodyText = (page) => page.evaluate(() => (document.body?.innerText ?? '').trim());

/// Closes the contributor nudge ("Not now") if it is up; it shows once per open.
export async function dismissNudge(page, ms = 1500) {
  const later = page.getByRole('button', { name: 'Not now' });
  return later.first().waitFor({ timeout: ms }).then(() => later.first().click().then(() => true), () => false);
}

/// Opens [route] as [persona] (a full document load) and waits until ready.
export async function open(page, route, persona, opts) {
  await page.goto(withAs(route, persona), { waitUntil: 'commit', timeout: 60_000 });
  const r = await waitReady(page, opts);
  if (r.booted) await dismissNudge(page, 1200);
  return r;
}

/// Firestore lookup for route_params.json `query` values: id of the first [collection] doc whose
/// [field] == [value]. Local emulator (owner bearer) unless LIVE_MODE=staging (test owner's token).
export async function lookupId({ collection, field, value }) {
  const { firstWhere } = await import('./specs/helpers.mjs');
  const doc = await firstWhere(collection, field, value);
  return doc?.name?.split('/').pop() ?? null;
}

const COURSE_RE = /[A-Z]{2,5} [A-Z]\d{3}/g;
/// Representatives page (lib/features/more/representatives_page.dart): Flutter merges the course rows into
/// one group label, so the Volunteer/Withdraw button of [course] is found by order: the rows with no CR
/// ("No CR appointed yet", "You offered to be CR") each have one button, in label order. -1 when absent.
export function crButtonIndex(label, course) {
  const codes = [...String(label).matchAll(COURSE_RE)];
  let n = 0;
  for (let i = 0; i < codes.length; i++) {
    const seg = label.slice(codes[i].index, codes[i + 1]?.index ?? label.length);
    const has = /No CR appointed yet|You offered to be CR/.test(seg);
    if (codes[i][0] === course) return has ? n : -1;
    if (has) n++;
  }
  return -1;
}

/// { button, name } for [course]'s Volunteer/Withdraw button on the Representatives page, or null.
export async function crButton(page, course) {
  const group = page.getByRole('group', { name: course }).last();
  if (!(await group.count())) return null;
  const label = await group.evaluate((el) => el.getAttribute('aria-label') ?? el.innerText ?? '');
  const i = crButtonIndex(label, course);
  if (i < 0) return null;
  const buttons = await group.getByRole('button', { name: /^(Volunteer|Withdraw)$/ }).all();
  if (!buttons[i]) return null;
  return { button: buttons[i], name: (await buttons[i].evaluate((el) => el.getAttribute('aria-label') ?? el.innerText ?? '')).trim() };
}
