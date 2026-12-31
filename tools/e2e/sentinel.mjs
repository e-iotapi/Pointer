#!/usr/bin/env node
// Staging sentinel: a seeded, coverage-guided explorer that drives the real app as the test personas and
// judges every step with the Break Oracle (sentinel_oracle.mjs), while measuring performance.
//   node tools/e2e/sentinel.mjs [--target staging|local] [--base-url <url>] [--seed <N>] [--mode explore|readonly]
//        [--steps <N>] [--personas <csv>] [--route-budget <N>] [--out build/qa/sentinel] [--history-in <file>] [--strict]
//        [--concurrency <N>]
// Personas run in parallel browser contexts (readonly: --concurrency, default 3 on CI, 2 here; explore: always 1),
// each on its own seeded PRNG, merged in --personas order so the report does not depend on scheduling.
// Phase A: least-visited routes per persona (open + hard reload, desktop and mobile) and denied-route probes.
// Phase B: stateful flows (search typing, tabs, back/forward/reload); in explore mode real mutations
//          (theme toggle, volunteer/withdraw) verified across a reload and put back.
// Phase C: a bounded walk over live semantics controls, least-visited first.
// Writes <out>/findings.json, perf.json, perf_summary.md, history.json, shots/, traces/. Exit 1 on P0/P1
// findings (P2 too with --strict), 0 otherwise; 3 if the sentinel itself broke (artifacts still written).
import { createHash } from 'node:crypto';
import { existsSync, mkdirSync, readFileSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';
import { spawn } from 'node:child_process';
import { pathToFileURL } from 'node:url';
import { VIEWPORTS, bodyText, crButton, dismissNudge, lookupId, waitReady, withAs } from './browse.mjs';
import { ROOT, expectedPath, loadContract, loadRegistry, pathOf, resolveRoute, routeTable } from './contract.mjs';
import { evaluatePerf, evaluateStep, renderPerfMarkdown, summarizePerf } from './sentinel_oracle.mjs';

export const DEFAULT_PERSONAS = 'student_full,student_dual,cr,president,admin,owner';
const STAGING_URL = 'https://pointer-staging.web.app';
const LOCAL_URL = 'http://127.0.0.1:5050';
const INTERACTIVE = ['button', 'link', 'tab', 'textbox', 'checkbox', 'switch', 'combobox'];
// Never pressed by the walk: leaving the session, external hand-offs, and writes no reseed undoes cleanly.
const NEVER = /sign ?out|log ?out|enable accessibility|delete|revoke|publish|merge|upload|appoint|grant|approve|reject|succession|confirm|reset|import|export|download|install|report|whatsapp|mail|call|telegram|instagram|linkedin|open in|switch to (beta|stable)/i;
// Writes the walk may make only in explore mode (staging is reseeded after an explore run).
const WRITES = /save|submit|post|send|add|volunteer|withdraw|dismiss|remove|clear|bookmark|apply|edit|rename|vote|flag|rate|stars?\b/i;
const PROBES = ['/admin/people', '/admin/owners', '/admin/notices'];

/// Deterministic PRNG (mulberry32).
export function mulberry32(seed) {
  let a = seed >>> 0;
  return () => {
    a = (a + 0x6d2b79f5) >>> 0;
    let t = a;
    t = Math.imul(t ^ (t >>> 15), t | 1);
    t ^= t + Math.imul(t ^ (t >>> 7), t | 61);
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };
}
/// [baseSeed] mixed with [persona] (a persona or `persona@viewport` key): each persona's stream is the same
/// whichever worker runs it and whatever ran before, so a one-persona replay reproduces it.
export const derivePersonaSeed = (baseSeed, persona) =>
  (baseSeed ^ parseInt(createHash('sha256').update(persona).digest('hex').slice(0, 8), 16)) >>> 0;

/// How many personas run at once. explore writes to staging, so it never runs personas side by side.
export function resolveConcurrency({ mode, requested, isCi = Boolean(process.env.CI) }) {
  if (mode !== 'readonly') return 1;
  const n = Math.floor(Number(requested));
  return requested != null && requested !== '' && Number.isFinite(n) && n >= 1 ? n : isCi ? 3 : 2;
}

/// Output files already being written this process (shots, traces): true for the first caller only.
const claimed = new Set();
const claim = (path) => !claimed.has(path) && Boolean(claimed.add(path));

/// Flutter web's hidden "Enable accessibility" button (flt-semantics-placeholder): pressing it only turns
/// semantics on, so the walk would report it as a dead control.
export const isAccessibilityPlaceholder = (label) => /^enable accessibility$/i.test(String(label ?? '').trim());

/// Runs [fn](item, index) over [items], at most [n] at a time; results in [items] order.
export async function runPool(items, n, fn) {
  const out = new Array(items.length);
  let next = 0;
  const worker = async () => { while (next < items.length) { const i = next++; out[i] = await fn(items[i], i); } };
  await Promise.all(Array.from({ length: Math.max(1, Math.min(n, items.length)) }, worker));
  return out;
}

export function parseArgs(argv) {
  const val = (f, d) => { const i = argv.indexOf(f); return i >= 0 && argv[i + 1] !== undefined ? argv[i + 1] : d; };
  const target = val('--target', 'staging');
  if (!['staging', 'local'].includes(target)) throw new Error(`--target ${target}: use staging or local`);
  const mode = val('--mode', 'readonly');
  if (!['explore', 'readonly'].includes(mode)) throw new Error(`--mode ${mode}: use explore or readonly`);
  const seedArg = val('--seed', '');
  return {
    target, mode,
    concurrency: resolveConcurrency({ mode, requested: val('--concurrency', null) }),
    baseUrl: val('--base-url', target === 'staging' ? STAGING_URL : LOCAL_URL).replace(/\/$/, ''),
    seed: seedArg === '' ? Math.floor(Date.now() / 1000) : Number(seedArg) >>> 0,
    steps: Math.max(0, Number(val('--steps', '20'))),
    routeBudget: Math.max(1, Number(val('--route-budget', '8'))),
    personas: val('--personas', DEFAULT_PERSONAS).split(',').map((s) => s.trim()).filter(Boolean),
    out: val('--out', 'build/qa/sentinel'),
    historyIn: val('--history-in', null),
    strict: argv.includes('--strict'),
  };
}

export function replayCommand(o, persona) {
  return ['node tools/e2e/sentinel.mjs', `--target ${o.target}`, o.target === 'staging' && o.baseUrl === STAGING_URL ? '' : `--base-url ${o.baseUrl}`,
    `--seed ${o.seed}`, `--mode ${o.mode}`, `--steps ${o.steps}`, `--route-budget ${o.routeBudget}`, `--personas ${persona}`,
    `--history-in ${join(o.out, 'history.start.json')}`].filter(Boolean).join(' ');
}

// ---- history ------------------------------------------------------------------------------------

export function loadHistory(file) {
  try {
    const h = JSON.parse(readFileSync(file, 'utf8'));
    return { visits: h.visits ?? {}, perfHistory: h.perfHistory ?? [] };
  } catch { return { visits: {}, perfHistory: [] }; }
}
const vkey = (persona, route, label) => `${persona}|${route}|${label}`;
function visit(history, persona, route, label) {
  const k = vkey(persona, route, label);
  const v = history.visits[k] ?? { count: 0, last: null };
  history.visits[k] = { count: v.count + 1, last: new Date().toISOString() };
}
/// [items] least-visited first, then least recently tested, ties in seeded order.
export function byCoverage(items, keyOf, history, rand) {
  return items.map((it) => ({ it, v: history.visits[keyOf(it)] ?? { count: 0, last: null }, r: rand() }))
    .sort((a, b) => a.v.count - b.v.count || String(a.v.last ?? '').localeCompare(String(b.v.last ?? '')) || a.r - b.r)
    .map((x) => x.it);
}

// ---- the run ------------------------------------------------------------------------------------

class Run {
  constructor(o, { traceCap = 8 } = {}) {
    this.o = o;
    this.traceCap = traceCap;
    this.findings = new Map();
    this.notes = [];
    this.samples = { bootMs: null, nav: [], reload: [], action: [], longTasks: [], transferBytes: 0, requestCount: 0, heapBytes: null, pointerPerf: null };
    this.traces = 0;
    this.registry = loadRegistry();
    this.table = routeTable(this.registry, loadContract());
    this.templates = this.table.map((r) => ({ route: r.route, re: new RegExp(`^${r.route.replace(/:[A-Za-z]+/g, '[^/]+')}$`) }));
    this.redirects = [...(this.registry.redirects ?? []), ...(this.registry.redirect_aliases ?? [])];
  }

  templateOf(path) { return this.templates.find((t) => t.re.test(path))?.route ?? null; }

  async session(persona, vpName) {
    const vp = VIEWPORTS[vpName];
    const context = await this.browser.newContext({ baseURL: this.o.baseUrl, viewport: { width: vp.width, height: vp.height }, permissions: ['clipboard-read', 'clipboard-write'] });
    await context.tracing.start({ screenshots: true, snapshots: true });
    await context.tracing.startChunk();
    const page = await context.newPage();
    await page.addInitScript(() => {
      window.__sentinel = { longTasks: [] };
      try {
        new PerformanceObserver((list) => { for (const e of list.getEntries()) window.__sentinel.longTasks.push(e.duration); })
          .observe({ entryTypes: ['longtask'] });
      } catch { /* no longtask support */ }
    });
    const { attachDiagnostics } = await import('./specs/diagnostics.mjs'); // pulls @playwright/test; keep it off the t0-tools import path
    const s = { persona, vpName, context, page, diag: attachDiagnostics(page), log: [], requests: 0, rand: mulberry32(derivePersonaSeed(this.o.seed, `${persona}@${vpName}`)), booted: false };
    page.on('request', () => { s.requests++; this.samples.requestCount++; });
    page.on('popup', (p) => p.close().catch(() => {}));
    try {
      const cdp = await context.newCDPSession(page);
      await cdp.send('Network.enable');
      cdp.on('Network.loadingFinished', (e) => { this.samples.transferBytes += e.encodedDataLength ?? 0; });
    } catch { /* not Chromium */ }
    return s;
  }

  async close(s) {
    try {
      const m = await s.page.evaluate(() => ({
        heap: performance.memory?.usedJSHeapSize ?? null,
        perf: window.pointerPerf ? { summary: { reads: window.pointerPerf.summary().reads, writes: window.pointerPerf.summary().writes }, timings: JSON.parse(window.pointerPerf.timings()) } : null,
      }));
      if (Number.isFinite(m.heap)) this.samples.heapBytes = Math.max(this.samples.heapBytes ?? 0, m.heap);
      if (m.perf && !this.samples.pointerPerf) this.samples.pointerPerf = m.perf;
    } catch { /* page gone */ }
    await s.context.tracing.stop().catch(() => {});
    await s.context.close().catch(() => {});
  }

  async sig(page) {
    return page.evaluate(() => {
      const nodes = [...document.querySelectorAll('[role],flt-semantics')];
      const state = nodes.map((n) => `${n.getAttribute('role') ?? ''}:${n.getAttribute('aria-label') ?? ''}:${n.getAttribute('aria-selected') ?? ''}${n.getAttribute('aria-checked') ?? ''}${n.getAttribute('aria-pressed') ?? ''}${n.getAttribute('aria-expanded') ?? ''}`).join('|');
      let h = 0;
      for (let i = 0; i < state.length; i++) h = (Math.imul(31, h) + state.charCodeAt(i)) | 0;
      return { url: location.pathname + location.search, text: (document.body?.innerText ?? '').trim().slice(0, 4000), semantics: `${nodes.length}#${h}` };
    }).catch(() => ({ url: page.url(), text: '', semantics: '' }));
  }

  async drainLongTasks(page) {
    const lt = await page.evaluate(() => (window.__sentinel ? window.__sentinel.longTasks.splice(0) : [])).catch(() => []);
    this.samples.longTasks.push(...lt);
    return lt;
  }

  async controls(page) {
    return page.evaluate((roles) => {
      const vw = window.innerWidth;
      const scrollableX = (el) => {
        for (let p = el.parentElement; p; p = p.parentElement) {
          const o = getComputedStyle(p).overflowX;
          if ((o === 'auto' || o === 'scroll') && p.scrollWidth > p.clientWidth) return true;
        }
        return false;
      };
      return [...document.querySelectorAll(roles.map((r) => `[role="${r}"]`).join(',') + ',input,textarea')]
        .filter((el) => el.getAttribute('aria-hidden') !== 'true')
        .map((el) => {
          const r = el.getBoundingClientRect();
          const role = el.getAttribute('role') ?? (el.tagName === 'INPUT' || el.tagName === 'TEXTAREA' ? 'textbox' : '');
          return {
            role, label: (el.getAttribute('aria-label') ?? el.innerText ?? el.getAttribute('placeholder') ?? '').trim().slice(0, 80),
            x: r.x, y: r.y, width: r.width, height: r.height, vw,
            enabled: el.getAttribute('aria-disabled') !== 'true' && !el.disabled,
            active: ['aria-selected', 'aria-current', 'aria-pressed'].some((a) => ['true', 'page'].includes(el.getAttribute(a) ?? '')),
            scrollable: scrollableX(el),
          };
        })
        .filter((c) => c.label && !/^enable accessibility$/i.test(c.label));
    }, INTERACTIVE).catch(() => []);
  }

  /// Opens [route] (a full load) as the session persona; returns { ms, ok }.
  async open(s, route) {
    const t0 = Date.now();
    try {
      await s.page.goto(withAs(route, s.persona), { waitUntil: 'commit', timeout: 60_000 });
    } catch (e) {
      this.notes.push(`${s.persona}@${s.vpName}: goto ${route} failed: ${e.message.split('\n')[0]}`);
      return { ms: Date.now() - t0, booted: false, stuck: false };
    }
    const r = await waitReady(s.page, { bootMs: 45_000, spinnerMs: 15_000 });
    if (r.booted) await dismissNudge(s.page, 1200);
    return { ...r, ms: Date.now() - t0 };
  }

  async observe(s, step, extra = {}, ctx = {}) {
    const path = pathOf(s.page.url());
    const snap = s.diag.snapshot();
    s.diag.reset();
    const obs = {
      step, persona: s.persona, path, url: s.page.url(),
      text: await bodyText(s.page).catch(() => ''),
      consoleErrors: snap.consoleErrors, pageErrors: snap.pageErrors, requests: snap.failedRequests,
      viewport: s.page.viewportSize(), longTasks: await this.drainLongTasks(s.page), ...extra,
    };
    if (obs.viewport?.width <= 480 && !obs.layout) obs.layout = await this.controls(s.page);
    const full = { signedIn: true, validRoute: Boolean(this.templateOf(path)) || ctx.denied, appOrigin: new URL(this.o.baseUrl).origin, redirects: this.redirects, ...ctx };
    s.log.push(`${step} ${path}${extra.action?.label ? ` [${extra.action.label}]` : ''}${extra.input ? ` [typed ${extra.input.typed}]` : ''}`);
    for (const f of evaluateStep(obs, full)) await this.record(f, s, obs);
    return obs;
  }

  async record(f, s, obs) {
    const prev = this.findings.get(f.fingerprint);
    if (prev) { prev.occurrences++; return; }
    const id = f.fingerprint.slice(0, 16);
    const entry = {
      ...f, persona: s?.persona ?? null, viewport: s?.vpName ?? null, step: obs?.step ?? 'perf', occurrences: 1,
      replayCommand: replayCommand(this.o, s?.persona ?? this.o.personas.join(',')),
      steps: s ? s.log.slice(-12) : [],
      consoleErrors: (obs?.consoleErrors ?? []).slice(0, 5), failedRequests: (obs?.requests ?? []).slice(0, 5),
      screenshot: null, trace: null,
    };
    if (s) {
      // Personas run side by side in separate Runs: claim each file synchronously so only one writes it.
      const shot = join(this.o.out, 'shots', `${id}.png`);
      const trace = join(this.o.out, 'traces', `${id}.zip`);
      const ownShot = claim(shot);
      const ownTrace = this.traces < this.traceCap && claim(trace);
      if (ownShot) {
        mkdirSync(join(this.o.out, 'shots'), { recursive: true });
        if (await s.page.screenshot({ path: shot }).then(() => true, () => false)) entry.screenshot = shot;
      }
      if (ownTrace) {
        mkdirSync(join(this.o.out, 'traces'), { recursive: true });
        if (await s.context.tracing.stopChunk({ path: trace }).then(() => true, () => false)) { entry.trace = trace; this.traces++; }
        await s.context.tracing.startChunk().catch(() => {});
      }
    }
    this.findings.set(f.fingerprint, entry);
    console.log(`  ${f.severity} ${f.code} ${f.route}${s ? ` (${s.persona})` : ''}: ${f.message}`);
  }

  // Phase A ---------------------------------------------------------------------------------------
  async phaseA(s, history, { budget, probes }) {
    const allowed = this.table.filter((r) => r.personas.includes(s.persona));
    const denied = this.table.filter((r) => r.denied.includes(s.persona));
    const keyOf = (r) => vkey(s.persona, r.route, `(route@${s.vpName})`);
    for (const r of byCoverage(allowed, keyOf, history, s.rand).slice(0, budget)) {
      let url;
      try { url = await resolveRoute(r.route, { persona: s.persona, resolveQuery: lookupId }); } catch (e) { this.notes.push(`${r.route}: ${e.message}`); continue; }
      const want = expectedPath(url, this.registry);
      const first = !s.booted;
      const nav = await this.open(s, url);
      s.booted ||= nav.booted;
      if (first) this.samples.bootMs ??= nav.ms; else if (nav.booted) this.samples.nav.push({ route: r.route, ms: nav.ms });
      await this.observe(s, 'route', { booted: nav.booted, stuckMs: nav.stuck ? 15_001 : 0, navMs: first ? undefined : nav.ms, bootMs: first ? nav.ms : undefined }, { expectedPath: want, warm: !first });
      const rl = await this.reload(s);
      if (rl.booted) this.samples.reload.push({ route: r.route, ms: rl.ms });
      await this.observe(s, 'reload', { booted: rl.booted, stuckMs: rl.stuck ? 15_001 : 0, reloadMs: rl.ms }, { expectedPath: want });
      visit(history, s.persona, r.route, `(route@${s.vpName})`);
    }
    if (!probes) return;
    const deniedKey = (r) => vkey(s.persona, r.route, '(deny)');
    const picks = [...denied.filter((r) => PROBES.includes(r.route)), ...byCoverage(denied.filter((r) => !PROBES.includes(r.route)), deniedKey, history, s.rand).slice(0, 3)];
    for (const r of picks) {
      let url;
      try { url = await resolveRoute(r.route, { persona: s.persona, resolveQuery: lookupId }); } catch (e) { this.notes.push(`${r.route}: ${e.message}`); continue; }
      const nav = await this.open(s, url);
      // The role gate may take a moment to load before it sends the persona home.
      if (nav.booted) await s.page.waitForURL((u) => /^\/(home|expected|compare|offshoot)$/.test(pathOf(u.href)), { timeout: 10_000 }).catch(() => {});
      await this.observe(s, 'deny', { booted: nav.booted }, { denied: true, expectedPath: url });
      visit(history, s.persona, r.route, '(deny)');
    }
  }

  async reload(s) {
    const t0 = Date.now();
    try {
      if (/[?&]as=/.test(s.page.url())) await s.page.reload({ waitUntil: 'commit', timeout: 60_000 });
      else await s.page.goto(withAs(pathOf(s.page.url()), s.persona), { waitUntil: 'commit', timeout: 60_000 });
    } catch { return { booted: false, stuck: false, ms: Date.now() - t0 }; }
    const r = await waitReady(s.page);
    if (r.booted) await dismissNudge(s.page, 1200);
    return { ...r, ms: Date.now() - t0 };
  }

  // Phase B ---------------------------------------------------------------------------------------
  async typeStress(s, route) {
    const nav = await this.open(s, route);
    if (!nav.booted) return this.observe(s, 'route', { booted: false }, { expectedPath: route });
    const box = s.page.getByRole('textbox').first();
    if (!(await box.waitFor({ state: 'visible', timeout: 10_000 }).then(() => true, () => false))) { this.notes.push(`${s.persona}: no textbox on ${route} for the typing stress`); return null; }
    const typed = 'EEE F311 Comm';
    await box.click();
    await s.page.keyboard.type(typed, { delay: 25 });
    await s.page.waitForTimeout(400);
    const value = await s.page.evaluate(() => document.activeElement?.value ?? null);
    if (value === null) { this.notes.push(`${s.persona}: ${route} textbox has no editable element in focus`); return null; }
    await this.observe(s, 'input', { input: { label: `search on ${route}`, typed, value } });
    await s.page.keyboard.press(process.platform === 'darwin' ? 'Meta+A' : 'Control+A');
    await s.page.keyboard.press('Backspace');
    await s.page.waitForTimeout(300);
    const cleared = await s.page.evaluate(() => document.activeElement?.value ?? null);
    return this.observe(s, 'input', { input: { label: `clear search on ${route}`, typed: '', value: cleared ?? '' } });
  }

  async clickTimed(s, locator, label) {
    const before = { ...(await this.sig(s.page)), requests: s.requests };
    const t0 = Date.now();
    await locator.click({ timeout: 5_000 });
    let after = before, responseMs = 0;
    while (Date.now() - t0 < 2_500) {
      await s.page.waitForTimeout(100);
      after = { ...(await this.sig(s.page)), requests: s.requests };
      if (after.url !== before.url || after.text !== before.text || after.semantics !== before.semantics) break;
    }
    responseMs = Date.now() - t0;
    await waitReady(s.page, { bootMs: 15_000, spinnerMs: 15_000 }).catch(() => {});
    after = { ...(await this.sig(s.page)), requests: s.requests };
    this.samples.action.push(responseMs);
    return { before, after, responseMs, label };
  }

  async homeTabs(s) {
    await this.open(s, '/home');
    for (const [label, path] of [['Expected', '/expected'], ['Compare', '/compare'], ['Offshoot', '/offshoot']]) {
      const b = s.page.getByRole('button', { name: label, exact: true }).first();
      if (!(await b.count())) { this.notes.push(`${s.persona}: no "${label}" tab`); continue; }
      const a = await this.clickTimed(s, b, label);
      await this.observe(s, 'click', { action: { ...a, role: 'button', enabled: true, active: false } }, { expectedPath: path });
    }
    await s.page.goBack().catch(() => {});
    await waitReady(s.page, { bootMs: 15_000 });
    await this.observe(s, 'back', {}, { expectedPath: '/compare' });
    await s.page.goForward().catch(() => {});
    await waitReady(s.page, { bootMs: 15_000 });
    await this.observe(s, 'forward', {}, { expectedPath: '/offshoot' });
    const rl = await this.reload(s);
    await this.observe(s, 'reload', { booted: rl.booted, reloadMs: rl.ms }, { expectedPath: '/offshoot' });
  }

  async selected(page, name) {
    const b = page.getByRole('button', { name, exact: true }).first();
    if (!(await b.count())) return null;
    return b.evaluate((el) => ['aria-selected', 'aria-pressed', 'aria-checked', 'aria-current'].some((a) => el.getAttribute(a) === 'true'));
  }

  async themeRoundTrip(s) {
    await this.open(s, '/settings');
    const dark = await this.selected(s.page, 'Dark');
    const light = await this.selected(s.page, 'Light');
    if (dark === null || light === null || dark === light) { this.notes.push(`${s.persona}: theme state unreadable on /settings (Light ${light}, Dark ${dark})`); return; }
    const from = dark ? 'Dark' : 'Light', to = dark ? 'Light' : 'Dark';
    const a = await this.clickTimed(s, s.page.getByRole('button', { name: to, exact: true }).first(), to);
    await this.observe(s, 'click', { action: { ...a, role: 'button', enabled: true, active: false } }, { expectedPath: '/settings' });
    await s.page.waitForTimeout(2000); // the circle reveal, then the save
    await this.reload(s);
    const now = (await this.selected(s.page, 'Dark')) ? 'Dark' : 'Light';
    await this.observe(s, 'mutation', { persist: { what: 'theme', expected: to, actual: now } }, { expectedPath: '/settings' });
    await s.page.getByRole('button', { name: from, exact: true }).first().click({ timeout: 5_000 }).catch(() => {});
    await s.page.waitForTimeout(1500); // let the restore save
  }

  async volunteerRoundTrip(s) {
    const course = 'EEE F313';
    const state = async () => (await crButton(s.page, course))?.name ?? null;
    await this.open(s, '/more/representatives');
    const vol = await crButton(s.page, course);
    if (vol?.name !== 'Volunteer') { this.notes.push(`student_full: ${course} shows ${vol?.name ?? 'no button'}, not Volunteer (seed changed or an offer is left open)`); return; }
    const a = await this.clickTimed(s, vol.button, `Volunteer ${course}`);
    await this.observe(s, 'click', { action: { ...a, role: 'button', enabled: true, active: false } }, { expectedPath: '/more/representatives' });
    await s.page.waitForTimeout(1500);
    await this.reload(s);
    await this.observe(s, 'mutation', { persist: { what: `${course} volunteer offer`, expected: 'Withdraw', actual: await state() } }, { expectedPath: '/more/representatives' });
    const wd = await crButton(s.page, course);
    if (wd?.name !== 'Withdraw') return;
    await this.clickTimed(s, wd.button, `Withdraw ${course}`);
    await s.page.waitForTimeout(1500);
    await this.reload(s);
    await this.observe(s, 'mutation', { persist: { what: `${course} withdrawal`, expected: 'Volunteer', actual: await state() } }, { expectedPath: '/more/representatives' });
  }

  async rosterTabs(s) {
    await this.open(s, '/admin/roster/volunteers');
    for (const name of [/^Maintainers$/, /^Volunteers · \d+$/]) {
      const tab = s.page.getByRole('button', { name }).or(s.page.getByRole('tab', { name })).first();
      if (!(await tab.count())) { this.notes.push(`${s.persona}: no roster tab ${name}`); continue; }
      const active = await tab.evaluate((el) => ['aria-selected', 'aria-pressed', 'aria-current'].some((x) => el.getAttribute(x) === 'true'));
      const a = await this.clickTimed(s, tab, String(name));
      await this.observe(s, 'click', { action: { ...a, role: 'tab', enabled: true, active } }, { expectedPath: pathOf(s.page.url()) });
    }
  }

  async phaseB(s) {
    const students = ['student_full', 'student_dual', 'student_hyd'];
    if (students.includes(s.persona)) {
      await this.typeStress(s, '/more/resources');
      await this.homeTabs(s);
    }
    if (['admin', 'owner'].includes(s.persona)) await this.typeStress(s, '/admin/course-tools/claim');
    if (['president', 'admin', 'owner'].includes(s.persona)) await this.rosterTabs(s);
    if (this.o.mode !== 'explore') return;
    await this.themeRoundTrip(s);
    if (s.persona === 'student_full') await this.volunteerRoundTrip(s);
  }

  // Phase C ---------------------------------------------------------------------------------------
  async phaseC(s, history, steps) {
    if (!s.booted) { const r = await this.open(s, '/home'); s.booted = r.booted; }
    for (let i = 0; i < steps; i++) {
      const roll = s.rand();
      const here = pathOf(s.page.url());
      const route = this.templateOf(here) ?? here;
      try {
        if (roll < 0.07) {
          await s.page.goBack({ timeout: 10_000 }).catch(() => {});
          await waitReady(s.page, { bootMs: 15_000 });
          await this.observe(s, 'back');
        } else if (roll < 0.12) {
          await s.page.goForward({ timeout: 10_000 }).catch(() => {});
          await waitReady(s.page, { bootMs: 15_000 });
          await this.observe(s, 'forward');
        } else if (roll < 0.17) {
          const rl = await this.reload(s);
          if (rl.booted) this.samples.reload.push({ route, ms: rl.ms });
          await this.observe(s, 'reload', { booted: rl.booted, reloadMs: rl.ms }, { expectedPath: here });
        } else if (roll < 0.22) {
          const next = s.page.viewportSize().width > 480 ? VIEWPORTS.mobile : VIEWPORTS.desktop;
          await s.page.setViewportSize(next);
          await s.page.waitForTimeout(800);
          await this.observe(s, 'viewport', {}, { expectedPath: here });
        } else {
          await this.walkControl(s, history, route, roll < 0.3);
        }
      } catch (e) {
        this.notes.push(`${s.persona}@${s.vpName} step ${i}: ${e.message.split('\n')[0]}`);
      }
      // Wandered off the app (an external link): come back.
      if (!s.page.url().startsWith(this.o.baseUrl)) await this.open(s, '/home');
    }
  }

  async walkControl(s, history, route, preferInput) {
    const all = (await this.controls(s.page)).filter((c) => c.enabled && c.width > 0 && c.height > 0 && c.x < c.vw && !NEVER.test(c.label)
      && !isAccessibilityPlaceholder(c.label)
      && (this.o.mode === 'explore' || !WRITES.test(c.label)));
    const inputs = all.filter((c) => c.role === 'textbox');
    const pool = preferInput && inputs.length ? inputs : all.filter((c) => c.role !== 'textbox');
    if (!pool.length) return this.observe(s, 'click', {}, {});
    const keyOf = (c) => vkey(s.persona, route, `${c.role}:${c.label}`);
    const c = byCoverage(pool, keyOf, history, s.rand)[0];
    visit(history, s.persona, route, `${c.role}:${c.label}`);
    const x = c.x + c.width / 2, y = c.y + c.height / 2;
    if (c.role === 'textbox') {
      const typed = `sentinel ${Math.floor(s.rand() * 1000)}`;
      await s.page.mouse.click(x, y);
      await s.page.waitForTimeout(200);
      const isEditable = await s.page.evaluate(() => ['INPUT', 'TEXTAREA'].includes(document.activeElement?.tagName ?? ''));
      if (!isEditable) return this.observe(s, 'click', {}, {});
      await s.page.keyboard.press(process.platform === 'darwin' ? 'Meta+A' : 'Control+A');
      await s.page.keyboard.type(typed, { delay: 20 });
      await s.page.waitForTimeout(300);
      const value = await s.page.evaluate(() => document.activeElement?.value ?? '');
      return this.observe(s, 'input', { input: { label: c.label, typed, value } });
    }
    const a = await this.clickTimed(s, { click: () => s.page.mouse.click(x, y) }, c.label);
    return this.observe(s, 'click', { action: { ...a, role: c.role, enabled: c.enabled, active: c.active } });
  }
}

/// Severity, then route, then fingerprint: the same findings always come out in the same order.
export const sortFindings = (findings) => findings.sort((a, b) => a.severity.localeCompare(b.severity)
  || String(a.route).localeCompare(String(b.route)) || a.fingerprint.localeCompare(b.fingerprint));

/// Folds the per-persona runs into [into] and [history] in --personas order (not finish order): a
/// fingerprint seen by several personas keeps the first persona's entry and sums the occurrences.
export function mergeRuns(into, history, personaRuns) {
  for (const { persona, run: r, visits } of personaRuns) {
    for (const [fp, f] of r.findings) {
      const prev = into.findings.get(fp);
      if (prev) { prev.occurrences += f.occurrences; prev.screenshot ??= f.screenshot; prev.trace ??= f.trace; } else into.findings.set(fp, f);
    }
    into.notes.push(...r.notes);
    const a = into.samples, b = r.samples;
    a.bootMs ??= b.bootMs;
    for (const k of ['nav', 'reload', 'action', 'longTasks']) a[k].push(...b[k]);
    a.transferBytes += b.transferBytes;
    a.requestCount += b.requestCount;
    if (b.heapBytes != null) a.heapBytes = Math.max(a.heapBytes ?? 0, b.heapBytes);
    a.pointerPerf ??= b.pointerPerf;
    for (const [k, v] of Object.entries(visits)) if (k.startsWith(`${persona}|`)) history.visits[k] = v;
  }
}

async function ensureLocalServer(baseUrl) {
  try { await fetch(baseUrl, { signal: AbortSignal.timeout(2000) }); return null; } catch { /* start it */ }
  const child = spawn(process.execPath, [join(ROOT, 'tools/e2e/serve.mjs')], { env: { ...process.env, PORT: new URL(baseUrl).port || '5050' }, stdio: 'ignore' });
  for (let i = 0; i < 30; i++) {
    await new Promise((r) => setTimeout(r, 500));
    try { await fetch(baseUrl, { signal: AbortSignal.timeout(1000) }); return child; } catch { /* wait */ }
  }
  child.kill();
  throw new Error(`no app at ${baseUrl}: build it (node tools/e2e/smart_run.mjs --dry-run shows how)`);
}

async function stagingSha(o) {
  if (process.env.STAGING_SHA) return process.env.STAGING_SHA;
  try {
    const v = await (await fetch(`${o.baseUrl}/version.json`, { signal: AbortSignal.timeout(5000) })).json();
    return v.build_number ?? v.version ?? 'unknown';
  } catch { return process.env.GITHUB_SHA ?? 'unknown'; }
}

export async function main(argv) {
  const o = parseArgs(argv);
  mkdirSync(o.out, { recursive: true });
  const histFile = join(o.out, 'history.json');
  const history = loadHistory(o.historyIn ?? histFile);
  writeFileSync(join(o.out, 'history.start.json'), JSON.stringify(history));
  if (o.target === 'staging') process.env.LIVE_MODE ??= 'staging';
  process.env.E2E_WORKERS = '1';
  const run = new Run(o);
  const started = new Date().toISOString();
  console.log(`sentinel: ${o.target} ${o.baseUrl} seed ${o.seed} mode ${o.mode} steps ${o.steps} personas ${o.personas.join(',')} concurrency ${o.concurrency}`);
  let server = null, crashed = null, personaRuns = [];
  const { chromium } = await import('@playwright/test');
  try {
    if (o.target === 'local') server = await ensureLocalServer(o.baseUrl);
    run.browser = await chromium.launch(existsSync('/opt/pw-browsers/chromium') ? { executablePath: '/opt/pw-browsers/chromium' } : {});
    const perPersona = Math.max(1, Math.ceil(o.steps / o.personas.length));
    const traceCap = Math.max(1, Math.ceil(8 / o.personas.length));
    // Each persona: its own Run (findings, notes, samples) and its own copy of the visit counts; its keys
    // start with `persona|`, so the copies never overlap.
    personaRuns = await runPool(o.personas, o.concurrency, async (persona) => {
      const pr = new Run(o, { traceCap });
      pr.browser = run.browser;
      const ph = { visits: { ...history.visits }, perfHistory: history.perfHistory };
      console.log(`- ${persona}`);
      try {
        const desk = await pr.session(persona, 'desktop');
        try {
          const warm = await pr.open(desk, '/');
          desk.booted = warm.booted;
          pr.samples.bootMs ??= warm.ms;
          await pr.observe(desk, 'route', { booted: warm.booted, stuckMs: warm.stuck ? 15_001 : 0, bootMs: warm.ms }, {});
          await desk.page.waitForTimeout(4000); // roles load and are saved before deep links
          await pr.phaseA(desk, ph, { budget: o.routeBudget, probes: true });
          await pr.phaseB(desk);
          await pr.phaseC(desk, ph, perPersona);
        } finally { await pr.close(desk); }
        const mob = await pr.session(persona, 'mobile');
        try {
          const warm = await pr.open(mob, '/');
          mob.booted = warm.booted;
          await mob.page.waitForTimeout(4000);
          await pr.phaseA(mob, ph, { budget: Math.max(1, Math.ceil(o.routeBudget / 2)), probes: false });
        } finally { await pr.close(mob); }
      } catch (e) {
        pr.crashed = e;
        console.error(`sentinel: ${persona} stopped early: ${e.stack ?? e}`);
      }
      return { persona, run: pr, visits: ph.visits };
    });
  } catch (e) {
    crashed = e;
    console.error(`sentinel: stopped early: ${e.stack ?? e}`);
  } finally {
    await run.browser?.close().catch(() => {});
    server?.kill();
  }

  mergeRuns(run, history, personaRuns);
  crashed ??= personaRuns.find((p) => p.run.crashed)?.run.crashed ?? null;
  const perf = summarizePerf(run.samples);
  // Compare only with runs at the same concurrency; entries from before concurrency existed ran one at a time.
  const sameConc = history.perfHistory.filter((h) => (h.concurrency ?? 1) === o.concurrency);
  for (const f of evaluatePerf(perf, sameConc)) await run.record(f, null, null);
  const findings = sortFindings([...run.findings.values()]);
  const counts = { P0: 0, P1: 0, P2: 0 };
  for (const f of findings) counts[f.severity]++;
  const sha = await stagingSha(o);
  const report = {
    run: { target: o.target, baseUrl: o.baseUrl, seed: o.seed, mode: o.mode, steps: o.steps, personas: o.personas, concurrency: o.concurrency, sha, startedAt: started, finishedAt: new Date().toISOString(), crashed: crashed ? String(crashed.message ?? crashed) : null },
    counts, findings, notes: run.notes,
  };
  writeFileSync(join(o.out, 'findings.json'), JSON.stringify(report, null, 2));
  const md = renderPerfMarkdown(perf, sameConc);
  writeFileSync(join(o.out, 'perf.json'), JSON.stringify({ sha, seed: o.seed, concurrency: o.concurrency, at: report.run.finishedAt, ...perf }, null, 2));
  writeFileSync(join(o.out, 'perf_summary.md'), md);
  if (!crashed) history.perfHistory = [...history.perfHistory, { sha, at: report.run.finishedAt, concurrency: o.concurrency, ...perf, pointerPerf: undefined }].slice(-20);
  writeFileSync(histFile, JSON.stringify(history, null, 1));

  console.log(`\n${md}`);
  console.log(`sentinel: ${findings.length} finding(s): P0 ${counts.P0}, P1 ${counts.P1}, P2 ${counts.P2}; ${run.notes.length} note(s); ${join(o.out, 'findings.json')}`);
  if (crashed) return 3;
  return counts.P0 + counts.P1 > 0 || (o.strict && counts.P2 > 0) ? 1 : 0;
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  main(process.argv.slice(2)).then((c) => { process.exitCode = c; }, (e) => { console.error(`sentinel: ${e.message}`); process.exitCode = 3; });
}
