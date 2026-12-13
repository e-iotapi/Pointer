// Repeatable perf script against staging (Tester's 8 steps), Chrome throttled
// like PERF_BASELINE.md (4x CPU, 300 ms, 1.6 Mbps). Prints one table.
//   node perf_run.mjs [runs=5] [role=student_hyd]
//   NOSEM=1 node perf_run.mjs ...   # ?semantics=0, taps replay coords.json from a normal run
// Raw per-run JSON: tools/perf_out/chrome/ (gitignored).
import { chromium } from '@playwright/test';
import { existsSync, mkdirSync, readFileSync, writeFileSync } from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { settled } from './specs/helpers.mjs';

const BASE = process.env.BASE_URL ?? 'https://pointer-staging.web.app';
const RUNS = Number(process.argv[2] ?? 5);
const ROLE = process.argv[3] ?? 'student_hyd';
const OUT = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '../perf_out/chrome');
const MISSED = 16.7 * 1.5; // a rAF gap this long means at least one vsync was missed
const NOSEM = process.env.NOSEM === '1';
const COORDS_FILE = path.join(OUT, 'coords.json');
const coords = existsSync(COORDS_FILE) ? JSON.parse(readFileSync(COORDS_FILE, 'utf8')) : {};
if (NOSEM && !Object.keys(coords).length) throw new Error('NOSEM needs coords.json: do one normal run first');

// Runs in the page before the app: rAF gaps and long tasks for the current step.
const COLLECTOR = () => {
  window.__pf = { frames: [], long: [] };
  window.addEventListener('flutter-first-frame', () => { window.__pfFirstFrame = performance.now(); }, { once: true });
  // The app calls this when its last tier has loaded (lib/app/tier_loader.dart); absent in a build without tiers.
  window.__pointerTiersDone = () => { performance.mark('tiers-done'); window.__pfTiers = performance.now(); };
  let last = 0;
  const tick = (t) => { if (last) window.__pf.frames.push(t - last); last = t; requestAnimationFrame(tick); };
  requestAnimationFrame(tick);
  new PerformanceObserver((l) => l.getEntries().forEach((e) => window.__pf.long.push(e.duration)))
    .observe({ type: 'longtask', buffered: true });
};

const btn = (page, name) => page.getByRole('button', { name }).first();
// Park the mouse after each tap: a hover tooltip renames the button (and costs frames).
// Without semantics there is nothing to find: replay the centre recorded on a normal run,
// then wait a fixed time (so NOSEM wall times aren't comparable; frame stats are).
// Keyed by tap order, not name: the semester row scrolls to the selection, so one
// button's position depends on what was tapped before it.
let tapN = 0;
const tapKey = (name) => `${tapN}:${name}`;
const tap = async (page, name) => {
  const key = tapKey(name); tapN++;
  if (NOSEM) {
    const c = coords[key];
    if (!c) throw new Error(`no coords for ${name}`);
    const before = process.env.VERIFY && (await page.screenshot());
    await page.mouse.click(c.x, c.y); await page.mouse.move(2, 400); await page.waitForTimeout(700);
    if (before && before.equals(await page.screenshot())) console.log(`VERIFY: tap ${name} changed nothing`);
    return;
  }
  const b = btn(page, name);
  const box = await b.boundingBox();
  if (box) coords[key] = { x: box.x + box.width / 2, y: box.y + box.height / 2 };
  await b.click(); await page.mouse.move(2, 400); await settled(page);
};

const dismiss = async (p) => { // the Contributor invitation, shown on each open of a contributor screen
  if (NOSEM) { await p.waitForTimeout(700); return; }
  const n = btn(p, /^Not now$/);
  if (await n.isVisible({ timeout: 1500 }).catch(() => false)) { await n.click(); await settled(p).catch(() => {}); }
};

// Open every screen under More; "without error" = it shows, no Retry button, no uncaught page error.
const SCREENS = ['Representatives', 'Course reviews', 'Resources', 'Contributor Leaderboard'];
async function openScreens(page, errs) {
  const out = { ok: 0, total: SCREENS.length, failed: [] };
  for (const n of SCREENS) {
    const before = errs.length;
    try {
      await btn(page, /^More$/).click({ timeout: 15_000 }); await settled(page).catch(() => {});
      await btn(page, new RegExp(`^${n}`)).click({ timeout: 15_000 }); await settled(page).catch(() => {});
      await dismiss(page);
      await page.getByRole('button', { name: /^Back$/ }).first().waitFor({ timeout: 15_000 });
      if (await btn(page, /^Retry$/).isVisible()) throw new Error('Retry shown');
      if (errs.length > before) throw new Error(errs[before]);
      out.ok++;
    } catch (e) { out.failed.push(`${n}: ${e.message.split('\n')[0].slice(0, 80)}`); }
    for (let i = 0; i < 2; i++) { await page.goBack().catch(() => {}); await settled(page).catch(() => {}); }
  }
  return out;
}

const STEPS = [
  ['2 scroll home', async (p) => {
    await p.mouse.move(400, 400);
    for (let i = 0; i < 6; i++) { await p.mouse.wheel(0, 600); await p.waitForTimeout(120); }
    for (let i = 0; i < 6; i++) { await p.mouse.wheel(0, -600); await p.waitForTimeout(120); }
  }],
  ['3 tabs', async (p) => { for (const t of ['Expected', 'Compare', 'Actual']) await tap(p, new RegExp(`^${t}$`)); }],
  ['4 semester x4', async (p) => { for (const s of ['3 - 2', '3 - 1', '3 - 2', '3 - 1']) /* on screen at 390 px; ends where it starts (the app saves the semester) */ await tap(p, new RegExp(`^${s}$`)); }],
  ['5 theme x2', async (p) => {
    for (let i = 0; i < 2; i++) { await tap(p, /^Switch to (dark|light) mode$/); await p.waitForTimeout(800); }
  }],
  ['6 settings', async (p) => { await tap(p, /^Settings$/); await tap(p, /^(Close|Back)$/); }],
  // Steps 7 and 8 used to time out on the emulator: the "Become a Contributor" dialog covers the
  // screen on every open and nothing dismissed it, step 8 never opened More, and the seed has
  // no course rows. Now each dismisses the dialog and taps a row only if there is one.
  ['7 reviews', async (p) => {
    await tap(p, /^More$/); await tap(p, /^Course reviews/); await dismiss(p);
    const row = /[A-Z]{2,5} [A-Z]\d{3}/; // first course row, if the campus has any
    const has = NOSEM ? coords[tapKey(row)] : await btn(p, row).isVisible();
    if (has) await tap(p, row);
    for (let i = has ? 3 : 2; i > 0; i--) { await p.goBack(); await settled(p); }
  }],
  ['8 resources', async (p) => {
    await tap(p, /^More$/); await tap(p, /^Resources/); await dismiss(p);
    const dept = /^(?!Back|Close|Search)[A-Z][A-Z0-9]\b/; // first department row, if the campus has any
    const has = NOSEM ? coords[tapKey(dept)] : await btn(p, dept).isVisible();
    if (has) await tap(p, dept);
    for (let i = has ? 3 : 2; i > 0; i--) { await p.goBack(); await settled(p); }
  }],
];

// Requests worth a start/end time: engine, app code, Firebase SDK, analytics, fonts.
const WATCH = /identitytoolkit|securetoken|main\.dart|canvaskit|skwasm|firebase|gtag|googletagmanager|fonts\.g|\.(ttf|otf|woff2?)(\?|$)/;
let curStep = '1 cold load';
const bucket = (u) =>
  /main\.dart\.(js|mjs|wasm)/.test(u) ? 'main.dart' :
  /\.wasm(\?|$)/.test(u) ? 'engine wasm' :
  /canvaskit|skwasm/.test(u) ? 'engine js' :
  /\.(ttf|otf|woff2?)(\?|$)|fonts\.g/.test(u) ? 'fonts' :
  /firestore\.googleapis/.test(u) ? 'firestore' :
  /catalog/i.test(u) ? 'catalogue' : 'other';
const pct = (xs, q) => { if (!xs.length) return 0; const s = [...xs].sort((a, b) => a - b); return s[Math.min(s.length - 1, Math.floor(q * s.length))]; };
const r1 = (x) => Math.round(x * 10) / 10;

async function sample(page, fn) {
  await page.evaluate(() => { if (window.__pf) { window.__pf.frames = []; window.__pf.long = []; } });
  const t0 = Date.now();
  let error;
  try { await fn(page); } catch (e) {
    const lines = e.message.split('\n');
    error = [lines[0], ...lines.filter((l) => /waiting for|intercepts|not visible|not stable/.test(l)).slice(-2)].join(' | ');
    await page.screenshot({ path: path.join(OUT, `fail-${Date.now()}.png`) }).catch(() => {});
  }
  const ms = Date.now() - t0;
  await page.waitForTimeout(300);
  const { frames, long, heap } = await page.evaluate(() => ({ ...window.__pf, heap: performance.memory?.usedJSHeapSize ?? 0 }));
  return { ms, frames, long, heapMB: r1(heap / 1e6), error };
}

async function run(browser, i) {
  tapN = 0;
  curStep = '1 cold load';
  const ctx = await browser.newContext({ viewport: { width: 390, height: 844 } });
  const page = await ctx.newPage();
  await page.addInitScript(COLLECTOR);
  const errs = []; // uncaught page errors, for "screens opened without error"
  page.on('pageerror', (e) => errs.push(e.message));
  const cdp = await ctx.newCDPSession(page);
  await cdp.send('Network.enable');
  await cdp.send('Network.clearBrowserCache');
  await cdp.send('Emulation.setCPUThrottlingRate', { rate: 4 });
  await cdp.send('Network.emulateNetworkConditions', { offline: false, latency: 300, downloadThroughput: 1.6e6 / 8, uploadThroughput: 750e3 / 8 });
  // Bytes on the wire per request (CDP sees cross-origin sizes that Resource Timing hides).
  const urls = new Map(), kb = {}, sent = new Map(), wf = [];
  let t0 = null;
  cdp.on('Network.requestWillBeSent', (e) => {
    if (t0 == null && e.type === 'Document') t0 = e.timestamp;
    sent.set(e.requestId, { url: e.request.url, start: e.timestamp, step: curStep });
  });
  cdp.on('Network.responseReceived', (e) => urls.set(e.requestId, e.response.url));
  cdp.on('Network.loadingFinished', (e) => {
    const k = bucket(urls.get(e.requestId) ?? '');
    kb[k] = (kb[k] ?? 0) + e.encodedDataLength / 1024;
    const s = sent.get(e.requestId);
    if (s && t0 != null && WATCH.test(s.url)) {
      wf.push({ url: s.url.split('?')[0], step: s.step, kb: Math.round(e.encodedDataLength / 1024), start: Math.round((s.start - t0) * 1000), end: Math.round((e.timestamp - t0) * 1000) });
    }
  });

  let tti = null;
  const cold = await sample(page, async (p) => {
    await p.goto(`${BASE}/?as=${ROLE}${NOSEM ? '&semantics=0' : ''}${process.env.QS ?? ''}`);
    if (NOSEM) {
      await p.waitForFunction(() => window.__pfFirstFrame, null, { timeout: 60_000, polling: 50 });
      await p.waitForTimeout(3000); // no semantics, so no More button to wait for
    } else {
      await btn(p, /^More$/).waitFor({ timeout: 60_000 });
      tti = await p.evaluate(() => performance.now());
    }
  });
  cold.load = await page.evaluate(() => {
    let t = window.pointerPerf?.timings?.() ?? null;
    if (typeof t === 'string') t = JSON.parse(t);
    return {
      fcp: performance.getEntriesByName('first-contentful-paint')[0]?.startTime ?? null,
      firstFrame: window.__pfFirstFrame ?? null,
      startup: t,
    };
  });
  cold.load.tti = tti;
  // Fully loaded: the 'tiers-done' mark (TIERS=0 skips the wait, for a build without tiers).
  cold.load.full = process.env.TIERS === '0' ? null : await page.waitForFunction(() => window.__pfTiers, null, { timeout: 90_000, polling: 100 }).then((h) => h.jsonValue(), () => null);
  cold.load.kb = Object.fromEntries(Object.entries(kb).map(([k, v]) => [k, Math.round(v)]));
  const steps = { '1 cold load': cold };
  // WARM=1: navigate again in the same context (HTTP cache + site data kept) = a repeat visit.
  if (process.env.WARM !== '0' && !cold.error) {
    for (const k of Object.keys(kb)) delete kb[k];
    curStep = '1b warm load';
    let wtti = null;
    const warm = await sample(page, async (p) => {
      await p.goto(`${BASE}/?as=${ROLE}${NOSEM ? '&semantics=0' : ''}${process.env.QS ?? ''}`);
      await btn(p, /^More$/).waitFor({ timeout: 60_000 });
      wtti = await p.evaluate(() => performance.now());
    });
    warm.load = { firstFrame: await page.evaluate(() => window.__pfFirstFrame ?? null), tti: wtti,
      kb: Object.fromEntries(Object.entries(kb).map(([k, v]) => [k, Math.round(v)])) };
    if (!warm.error) warm.load.screens = await openScreens(page, errs);
    steps['1b warm load'] = warm;
    // OFFLINE=0 skips: load from closed (a new tab, same site data) with the network off.
    if (process.env.OFFLINE !== '0') {
      await page.evaluate(() => Promise.race([navigator.serviceWorker?.ready, new Promise((r) => setTimeout(r, 10_000))])).catch(() => {}); // a build without the worker never resolves ready
      await page.waitForTimeout(8000); // let the worker finish its precache
      // The test sign-in (?as=) needs the auth emulator on localhost, which Playwright's offline
      // switch would cut too. So "network off" = the app's own server drops every connection:
      // OFFLINE_CTL=<url> is a switch (GET /off, /on; the scratch server of the PR runs).
      const net = (on) => (process.env.OFFLINE_CTL ? fetch(`${process.env.OFFLINE_CTL}/${on ? 'on' : 'off'}`) : ctx.setOffline(!on));
      await net(false);
      const off = await ctx.newPage();
      const oerrs = [];
      off.on('pageerror', (e) => oerrs.push(e.message));
      await off.addInitScript(COLLECTOR);
      const ocdp = await ctx.newCDPSession(off);
      await ocdp.send('Emulation.setCPUThrottlingRate', { rate: 4 });
      let otti = null;
      const o = await sample(off, async (p) => {
        await p.goto(`${BASE}/?as=${ROLE}${process.env.QS ?? ''}`);
        await btn(p, /^More$/).waitFor({ timeout: 30_000 });
        otti = await p.evaluate(() => performance.now());
      });
      o.load = { firstFrame: await off.evaluate(() => window.__pfFirstFrame ?? null).catch(() => null), tti: otti };
      if (!o.error) o.load.screens = await openScreens(off, oerrs);
      steps['1c offline load'] = o;
      await net(true);
      await off.close();
    }
  }
  if (!cold.error) for (const [name, fn] of STEPS) { curStep = name; steps[name] = await sample(page, fn); }
  steps.waterfall = wf;
  await ctx.close();
  writeFileSync(path.join(OUT, `run-${Date.now()}-${i}.json`), JSON.stringify(steps));
  return steps;
}

mkdirSync(OUT, { recursive: true });
// GPU=1: headless on the real GPU (default headless Chrome is SwiftShader, which inflates frame readback).
const browser = await chromium.launch({ channel: 'chrome', args: process.env.GPU ? ['--enable-gpu', '--ignore-gpu-blocklist', '--use-angle=vulkan', '--enable-features=Vulkan'] : [] });
const runs = [];
for (let i = 1; i <= RUNS; i++) { runs.push(await run(browser, i)); process.stdout.write(`run ${i}/${RUNS} done\n`); }
await browser.close();
if (!NOSEM) writeFileSync(COORDS_FILE, JSON.stringify(coords));

console.log(`\n${RUNS} runs, ${ROLE}, ${BASE}${process.env.QS ?? ''}, ${process.env.GPU ? 'GPU' : 'SwiftShader'}${NOSEM ? ', semantics OFF (coordinate taps; wall ms not comparable)' : ''}\nstep\twall med/p90 ms\tframe med/p90/worst ms\t%missed\tlong>50ms/run\theap MB\terrors`);
for (const name of ['1 cold load', '1b warm load', '1c offline load', ...STEPS.map((s) => s[0])]) {
  const rs = runs.map((r) => r[name]).filter(Boolean);
  if (!rs.length) continue;
  const frames = rs.flatMap((r) => r.frames);
  const errs = rs.filter((r) => r.error);
  console.log([name,
    `${pct(rs.map((r) => r.ms), 0.5)}/${pct(rs.map((r) => r.ms), 0.9)}`,
    `${r1(pct(frames, 0.5))}/${r1(pct(frames, 0.9))}/${r1(Math.max(0, ...frames))}`,
    frames.length ? `${r1((100 * frames.filter((f) => f > MISSED).length) / frames.length)}%` : '-',
    r1(rs.reduce((a, r) => a + r.long.filter((d) => d > 50).length, 0) / (rs.length || 1)),
    pct(rs.map((r) => r.heapMB), 0.5),
    errs.length ? `${errs.length}x ${errs[0].error.slice(0, 240)}` : '',
  ].join('\t'));
}
const c = runs.map((r) => r['1 cold load'].load).filter(Boolean);
const med = (f) => Math.round(pct(c.map(f).filter((x) => x != null), 0.5));
console.log(`cold (med ms from navigation): splash FCP ${med((x) => x.fcp)}, first Flutter frame ${med((x) => x.firstFrame)}, first interaction ${med((x) => x.tti)}`);
// timings() may give one number or a list per step; take the first (one cold start per run).
const first = (v) => (Array.isArray(v) ? v[0] : v);
const steps0 = [...new Set(c.flatMap((x) => Object.keys(x.startup ?? {})))];
if (steps0.length) console.log(`startup (med ms): ${steps0.map((k) => `${k.replace('startup.', '')} ${med((x) => first(x.startup?.[k]))}`).join(', ')}`);
const keys = [...new Set(c.flatMap((x) => Object.keys(x.kb)))].sort();
console.log(`cold KB (med): ${keys.map((k) => `${k} ${med((x) => x.kb[k] ?? 0)}`).join(', ')}, total ${med((x) => Object.values(x.kb).reduce((a, b) => a + b, 0))}`);

// Waterfall: median start/end per watched file (by name), and every font with the step that fetched it.
const byFile = {};
for (const r of runs) for (const w of (r.waterfall ?? []).filter((x) => x.step === '1 cold load')) {
  const f = w.url.split('/').pop() || w.url;
  if (/\.(ttf|otf|woff2?)$|fonts\.g/.test(w.url)) continue;
  (byFile[f] ??= []).push(w);
}
console.log('waterfall (med ms from navigation, start→end, KB):');
for (const [f, ws] of Object.entries(byFile).sort((a, b) => pct(a[1].map((w) => w.start), 0.5) - pct(b[1].map((w) => w.start), 0.5)))
  console.log(`  ${f}\t${pct(ws.map((w) => w.start), 0.5)}→${pct(ws.map((w) => w.end), 0.5)}\t${pct(ws.map((w) => w.kb), 0.5)}`);
const fonts = new Map();
for (const r of runs) for (const w of r.waterfall ?? []) if (/\.(ttf|otf|woff2?)$|fonts\.g/.test(w.url)) fonts.set(`${w.url} | ${w.step}`, w.kb);
console.log(`fonts (url | step | KB):${[...fonts].map(([k, kb]) => `\n  ${k} | ${kb}`).join('') || ' none'}`);
const fl = runs.map((r) => r['1 cold load'].load?.full);
console.log(`fully loaded (tiers-done, ms from navigation), cold runs: [${fl.map((x) => (x == null ? 'n/a' : Math.round(x))).join(', ')}], median ${fl.some((x) => x != null) ? Math.round(pct(fl.filter((x) => x != null), 0.5)) : 'n/a'}`);
for (const [k, label] of [['1b warm load', 'warm'], ['1c offline load', 'offline']]) {
  const rs = runs.map((r) => r[k]).filter(Boolean);
  if (!rs.length) continue;
  const ff = rs.map((r) => r.load?.firstFrame).filter((x) => x != null);
  const sc = rs.map((r) => r.load?.screens);
  console.log(`${label}: first Flutter frame med ${ff.length ? Math.round(pct(ff, 0.5)) : 'none'} (${ff.length}/${rs.length} runs loaded${rs[0].error ? '; ' + rs.find((r) => r.error)?.error?.slice(0, 80) : ''}), screens opened without error ${sc.map((x) => (x ? `${x.ok}/${x.total}` : 'n/a')).join(' ')}${sc.flatMap((x) => x?.failed ?? []).slice(0, 4).map((f) => `\n  ! ${f}`).join('')}`);
}
const w = runs.map((r) => r['1b warm load']?.load).filter(Boolean);
if (w.length) {
  const wm = (f) => Math.round(pct(w.map(f).filter((x) => x != null), 0.5));
  console.log(`warm (repeat visit, med ms from its navigation): first Flutter frame ${wm((x) => x.firstFrame)}, first interaction ${wm((x) => x.tti)}, KB ${wm((x) => Object.values(x.kb).reduce((a, b) => a + b, 0))} (${[...new Set(w.flatMap((x) => Object.keys(x.kb)))].sort().map((k) => `${k} ${wm((x) => x.kb[k] ?? 0)}`).join(', ')})`);
}
