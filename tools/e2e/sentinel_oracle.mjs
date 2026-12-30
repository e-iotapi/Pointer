// Break Oracle for the staging sentinel (tools/e2e/sentinel.mjs): ten objective rules over what one
// step observed, plus run-level performance rules. Pure functions, no browser: sentinel_oracle.test.mjs
// drives every rule with synthetic observations.
//
// Observation (one per step; every field optional):
//   { step: 'route'|'reload'|'click'|'input'|'back'|'forward'|'viewport'|'mutation'|'deny',
//     persona, path, url, booted, text, stuckMs,
//     consoleErrors: [{ text }], pageErrors: [{ message }], requests: [{ url, status, method, body }],
//     action: { label, role, enabled, active, before: Sig, after: Sig, responseMs },   Sig = { url, text, semantics, requests }
//     input: { label, typed, value }, persist: { what, expected, actual },
//     layout: [{ label, role, x, y, width, height, scrollable }], viewport: { width, height },
//     navMs, reloadMs, bootMs, longTasks: [ms] }
// Context: { signedIn, validRoute, expectedPath, denied, appOrigin, workerOrigins: [..], redirects: [{from,to}], warm }
import { createHash } from 'node:crypto';

export const SEVERITY = {
  CRASH_EXCEPTION: 'P0', BLANK_OR_STUCK: 'P0', AUTH_GUARD_LEAK: 'P0',
  BACKEND_OR_RULES_ERROR: 'P1', USER_ERROR_BANNER: 'P1', BROKEN_NAV_OR_RELOAD: 'P1', STATE_NOT_PERSISTED: 'P1', INPUT_DROPPED_OR_BROKEN: 'P1',
  FROZEN_OR_DEAD_UI: 'P2', MOBILE_LAYOUT_CLIP: 'P2', PERF_REGRESSION: 'P2',
};
export const RULES = Object.keys(SEVERITY);

export const LIMITS = {
  spinnerMs: 15_000, stallMs: 2_500, warmNavMs: 5_000, coldBootMs: 30_000, longTaskMs: 2_500,
  p95Floor: 2_000, p95Factor: 2, minHistory: 5, clipSlackPx: 4, mobileMaxWidth: 480,
};

export const FLUTTER_EXCEPTION_RE = /RenderFlex overflowed|AssertionError|Assertion failed|Null check operator used on a null value|\bTypeError\b|\bRangeError\b|Bad state:|NoSuchMethodError|LateInitializationError|FirebaseException|Unhandled Exception|Another exception was thrown/;
export const FIRESTORE_CODE_RE = /\b(PERMISSION_DENIED|FAILED_PRECONDITION|INVALID_ARGUMENT|INTERNAL|UNAVAILABLE)\b|permission-denied|failed-precondition|invalid-argument|Missing or insufficient permissions/;
export const BANNER_STRINGS = ['That did not work', 'Not allowed', 'No connection', 'Something went wrong'];
export const NOT_FOUND_STRINGS = ["This page doesn't exist", 'Page not found'];
export const SIGN_IN_TEXT = 'Continue with Google';

const NOISE_RE = [
  /googletagmanager\.com|google-analytics\.com|doubleclick\.net|fonts\.googleapis\.com|fonts\.gstatic\.com/i,
  /\/favicon\.ico/,
  /\/Listen\/channel\?.*TYPE=terminate/, // Firestore closing its own channel on unload
  /net::ERR_ABORTED/,
];

/// Drops third-party and known-benign events ({ text } | { message } | { url }).
export function filterNoise(events = []) {
  return events.filter((e) => {
    const s = [e.text, e.message, e.url, e.failure].filter(Boolean).join(' ');
    return !NOISE_RE.some((re) => re.test(s));
  });
}

// ---- fingerprints --------------------------------------------------------------------------------

/// Path with volatile parts masked: query dropped, Firestore-style ids, long numbers, emails, uuids.
export function normalizeRoute(route = '') {
  let p = String(route);
  try { p = decodeURIComponent(new URL(p, 'http://x').pathname); } catch { /* keep */ }
  return p.split('/').map((s) => {
    if (/^[A-Za-z0-9]{20,}$/.test(s) || /^[0-9a-f-]{32,36}$/i.test(s)) return ':id';
    if (/^\d+$/.test(s)) return ':n';
    if (/@/.test(s)) return ':email';
    return s;
  }).join('/') || '/';
}

/// Message with timestamps, ids, numbers, emails and URL queries masked, whitespace collapsed.
export function normalizeSignature(sig = '') {
  return String(sig)
    .replace(/\d{4}-\d{2}-\d{2}[T ][\d:.]+Z?/g, '<ts>')
    .replace(/[\w.+-]+@[\w-]+(\.[\w-]+)+/g, '<email>')
    .replace(/\?[^\s"')]*/g, '?<q>')
    .replace(/\b[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\b/gi, '<uuid>')
    .replace(/\b[A-Za-z0-9]{20,}\b/g, '<id>')
    .replace(/\d+(\.\d+)?/g, '<n>')
    .replace(/\s+/g, ' ')
    .trim()
    .slice(0, 300);
}

export function computeFingerprint({ code, route, signature }) {
  return createHash('sha256').update(`${code}\n${normalizeRoute(route)}\n${normalizeSignature(signature)}`).digest('hex');
}

function finding(code, route, signature, message, evidence = {}) {
  const f = { code, severity: SEVERITY[code], route: normalizeRoute(route), signature: normalizeSignature(signature), message, evidence };
  f.fingerprint = computeFingerprint({ code, route, signature });
  return f;
}

// ---- per-step rules ------------------------------------------------------------------------------

const firstLine = (s) => String(s ?? '').split('\n')[0].slice(0, 300);
const sigOf = (s) => (s ? `${s.url ?? ''}|${(s.text ?? '').length}:${s.text ?? ''}|${s.semantics ?? ''}|${s.requests ?? 0}` : '');
const isFirstParty = (url, ctx) => {
  try {
    const u = new URL(url);
    if (ctx.appOrigin && u.origin === ctx.appOrigin) return true;
    return /(^|\.)(googleapis\.com|firebaseapp\.com|web\.app|workers\.dev)$/.test(u.hostname) || /^(127\.0\.0\.1|localhost)$/.test(u.hostname);
  } catch { return false; }
};
const isWorker = (url, ctx) => (ctx.workerOrigins ?? []).some((o) => String(url).startsWith(o)) || /workers\.dev/.test(String(url));
const intentional = (from, to, ctx) => (ctx.redirects ?? []).some((r) => (r.from === from || from.startsWith(`${r.from}/`)) && to.startsWith(r.to));

/// Findings for one observation. Each rule fires at most once per step.
export function evaluateStep(obs = {}, ctx = {}) {
  const out = [];
  const path = obs.path ?? (obs.url ? normalizeRoute(obs.url) : '/');
  const consoleErrors = filterNoise(obs.consoleErrors ?? []);
  const pageErrors = filterNoise(obs.pageErrors ?? []);
  const requests = filterNoise(obs.requests ?? []);
  const text = obs.text ?? '';

  // 1. CRASH_EXCEPTION
  const crash = pageErrors[0]?.message ?? consoleErrors.find((e) => FLUTTER_EXCEPTION_RE.test(e.text))?.text;
  if (crash) out.push(finding('CRASH_EXCEPTION', path, firstLine(crash), `Uncaught exception on ${path}: ${firstLine(crash)}`, { pageErrors, consoleErrors }));

  // 2. BLANK_OR_STUCK
  if (obs.booted === false) out.push(finding('BLANK_OR_STUCK', path, 'never-booted', `${path}: the loading screen never went away`));
  else if (obs.booted !== undefined && !text.trim()) out.push(finding('BLANK_OR_STUCK', path, 'blank', `${path}: no visible text after the page settled`));
  else if ((obs.stuckMs ?? 0) > LIMITS.spinnerMs) out.push(finding('BLANK_OR_STUCK', path, 'spinner', `${path}: progress indicator still up after ${obs.stuckMs} ms`, { stuckMs: obs.stuckMs }));
  else if (ctx.signedIn && text.includes(SIGN_IN_TEXT)) out.push(finding('BLANK_OR_STUCK', path, 'session-dropped', `${path}: a signed-in ${obs.persona ?? 'user'} was dropped to "${SIGN_IN_TEXT}"`));

  // 3. BACKEND_OR_RULES_ERROR (only for actions the persona is allowed to make)
  if (!ctx.denied) {
    const bad = requests.find((r) => isFirstParty(r.url, ctx) && (r.status >= 500 || (isWorker(r.url, ctx) && r.status >= 400)));
    const rulesMsg = [...consoleErrors.map((e) => e.text), ...requests.map((r) => r.body ?? '')].find((s) => FIRESTORE_CODE_RE.test(s));
    if (bad) out.push(finding('BACKEND_OR_RULES_ERROR', path, `${bad.method ?? 'GET'} ${bad.status} ${normalizeRoute(bad.url)}`, `${path}: ${bad.method ?? 'GET'} ${bad.url} answered ${bad.status}`, { request: bad }));
    else if (rulesMsg) out.push(finding('BACKEND_OR_RULES_ERROR', path, rulesMsg.match(FIRESTORE_CODE_RE)[0], `${path}: Firestore refused a valid action: ${firstLine(rulesMsg)}`, { message: firstLine(rulesMsg) }));
  }

  // 4. USER_ERROR_BANNER
  if (ctx.validRoute !== false && !ctx.denied) {
    const banner = [...BANNER_STRINGS, ...NOT_FOUND_STRINGS].find((s) => text.includes(s));
    if (banner) out.push(finding('USER_ERROR_BANNER', path, banner, `${path}: shows "${banner}"`));
  }

  // 5. AUTH_GUARD_LEAK / BROKEN_NAV_OR_RELOAD
  if (ctx.denied) {
    const probed = ctx.expectedPath ?? path;
    if (path === probed || (path !== '/home' && /^\/(admin|maintain)(\/|$)/.test(path)))
      out.push(finding('AUTH_GUARD_LEAK', probed, `${obs.persona ?? ''} stays`, `${obs.persona ?? 'a denied persona'} stayed on ${path} instead of being sent to /home`, { persona: obs.persona }));
  } else if (ctx.expectedPath && ['route', 'reload', 'back', 'forward'].includes(obs.step ?? 'route')) {
    const want = ctx.expectedPath;
    const notFound = NOT_FOUND_STRINGS.some((s) => text.includes(s));
    if (obs.booted === false && obs.step === 'reload') out.push(finding('BROKEN_NAV_OR_RELOAD', want, 'reload-crash', `${want}: a hard reload never booted`));
    else if (path !== want && !intentional(want, path, ctx))
      out.push(finding('BROKEN_NAV_OR_RELOAD', want, `${obs.step ?? 'route'} -> ${normalizeRoute(path)}`, `${want}: ${obs.step ?? 'route'} ended on ${path}`, { got: path }));
    else if (notFound && obs.step === 'reload') out.push(finding('BROKEN_NAV_OR_RELOAD', want, 'reload-404', `${want}: a hard reload shows the not-found page`));
  }

  // 6. STATE_NOT_PERSISTED
  if (obs.persist && JSON.stringify(obs.persist.actual) !== JSON.stringify(obs.persist.expected))
    out.push(finding('STATE_NOT_PERSISTED', path, obs.persist.what, `${path}: ${obs.persist.what} was ${JSON.stringify(obs.persist.expected)} before the reload, ${JSON.stringify(obs.persist.actual)} after`, obs.persist));

  // 7. INPUT_DROPPED_OR_BROKEN
  if (obs.input && obs.input.value !== obs.input.typed) {
    const kind = !obs.input.value ? 'cleared' : obs.input.value.length < obs.input.typed.length ? 'dropped' : 'mangled';
    out.push(finding('INPUT_DROPPED_OR_BROKEN', path, `${obs.input.label ?? 'textbox'} ${kind}`, `${path}: typed "${obs.input.typed}" into ${obs.input.label ?? 'a textbox'}, it holds "${obs.input.value}"`, obs.input));
  }

  // 8. FROZEN_OR_DEAD_UI
  const a = obs.action;
  if (a && a.enabled !== false && !a.active) {
    if (a.before && a.after && sigOf(a.before) === sigOf(a.after))
      out.push(finding('FROZEN_OR_DEAD_UI', path, `dead ${a.role ?? 'control'} ${a.label ?? ''}`, `${path}: clicking ${a.role ?? 'control'} "${a.label}" changed nothing (URL, semantics, text, network)`, { label: a.label }));
    else if ((a.responseMs ?? 0) > LIMITS.stallMs)
      out.push(finding('FROZEN_OR_DEAD_UI', path, `stall ${a.label ?? ''}`, `${path}: "${a.label}" took ${a.responseMs} ms to respond`, { responseMs: a.responseMs }));
  }

  // 9. MOBILE_LAYOUT_CLIP
  const vw = obs.viewport?.width;
  if (vw && vw <= LIMITS.mobileMaxWidth) {
    const clipped = (obs.layout ?? []).find((c) => !c.scrollable && (c.width <= 0 || c.height <= 0 || c.x + c.width > vw + LIMITS.clipSlackPx || c.x < -LIMITS.clipSlackPx));
    if (clipped) out.push(finding('MOBILE_LAYOUT_CLIP', path, `${clipped.role ?? 'control'} ${clipped.label ?? ''}`, `${path}: "${clipped.label}" is ${clipped.width <= 0 || clipped.height <= 0 ? 'zero-sized' : `clipped (x ${Math.round(clipped.x)}, width ${Math.round(clipped.width)}, viewport ${vw})`}`, { control: clipped }));
  }

  // 10. PERF_REGRESSION (step level)
  const longest = Math.max(0, ...(obs.longTasks ?? []));
  if (ctx.warm && (obs.navMs ?? 0) > LIMITS.warmNavMs) out.push(finding('PERF_REGRESSION', path, 'warm-nav', `${path}: warm navigation took ${obs.navMs} ms`, { navMs: obs.navMs }));
  else if ((obs.bootMs ?? 0) > LIMITS.coldBootMs) out.push(finding('PERF_REGRESSION', path, 'cold-boot', `${path}: cold boot took ${obs.bootMs} ms`, { bootMs: obs.bootMs }));
  else if (longest > LIMITS.longTaskMs) out.push(finding('PERF_REGRESSION', path, 'long-task', `${path}: a ${Math.round(longest)} ms main-thread long task during ${obs.step ?? 'a step'}`, { longTaskMs: longest }));

  return out;
}

// ---- performance ---------------------------------------------------------------------------------

export function percentile(values, p) {
  const v = values.filter((x) => Number.isFinite(x)).sort((a, b) => a - b);
  if (!v.length) return null;
  return v[Math.min(v.length - 1, Math.max(0, Math.ceil((p / 100) * v.length) - 1))];
}
const stats = (values) => ({ count: values.length, p50: percentile(values, 50), p95: percentile(values, 95), max: values.length ? Math.max(...values) : null });

/// samples: { bootMs, nav: [{route, ms}], reload: [{route, ms}], action: [ms], longTasks: [ms],
/// transferBytes, requestCount, heapBytes, pointerPerf } -> the summary perf.json and history keep.
export function summarizePerf(samples = {}) {
  const nav = samples.nav ?? [], reload = samples.reload ?? [], lt = samples.longTasks ?? [];
  return {
    bootMs: samples.bootMs ?? null,
    nav: { ...stats(nav.map((x) => x.ms)), slowest: [...nav].sort((a, b) => b.ms - a.ms).slice(0, 5) },
    reload: { ...stats(reload.map((x) => x.ms)), slowest: [...reload].sort((a, b) => b.ms - a.ms).slice(0, 5) },
    action: stats(samples.action ?? []),
    longTasks: { count: lt.length, maxMs: lt.length ? Math.max(...lt) : 0 },
    network: { bytes: samples.transferBytes ?? 0, requests: samples.requestCount ?? 0 },
    heapBytes: samples.heapBytes ?? null,
    pointerPerf: samples.pointerPerf ?? null,
  };
}

const median = (v) => percentile(v, 50);
/// Medians over past summaries: { runs, bootMs, navP95, reloadP95, actionP95 } (null where no data).
export function computeRollingMedian(perfHistory = []) {
  const pick = (f) => perfHistory.map(f).filter((x) => Number.isFinite(x));
  return {
    runs: perfHistory.length,
    bootMs: median(pick((h) => h.bootMs)),
    navP95: median(pick((h) => h.nav?.p95)),
    reloadP95: median(pick((h) => h.reload?.p95)),
    actionP95: median(pick((h) => h.action?.p95)),
  };
}

/// Run-level PERF_REGRESSION findings: absolute limits, then p95 > 2x the rolling median once there are
/// at least 5 prior runs and the p95 is over 2 s.
export function evaluatePerf(perfSummary, perfHistory = []) {
  const out = [];
  if (!perfSummary) return out;
  for (const s of perfSummary.nav?.slowest ?? [])
    if (s.ms > LIMITS.warmNavMs) out.push(finding('PERF_REGRESSION', s.route, 'warm-nav', `${s.route}: warm navigation took ${s.ms} ms`, { navMs: s.ms }));
  if ((perfSummary.bootMs ?? 0) > LIMITS.coldBootMs) out.push(finding('PERF_REGRESSION', '/', 'cold-boot', `cold boot took ${perfSummary.bootMs} ms`, { bootMs: perfSummary.bootMs }));
  if ((perfSummary.longTasks?.maxMs ?? 0) > LIMITS.longTaskMs) out.push(finding('PERF_REGRESSION', '/', 'long-task', `a ${Math.round(perfSummary.longTasks.maxMs)} ms main-thread long task`, { longTaskMs: perfSummary.longTasks.maxMs }));
  if (perfHistory.length >= LIMITS.minHistory) {
    const med = computeRollingMedian(perfHistory);
    for (const [metric, cur, base] of [['nav p95', perfSummary.nav?.p95, med.navP95], ['reload p95', perfSummary.reload?.p95, med.reloadP95], ['action p95', perfSummary.action?.p95, med.actionP95]])
      if (Number.isFinite(cur) && Number.isFinite(base) && cur > LIMITS.p95Floor && cur > LIMITS.p95Factor * base)
        out.push(finding('PERF_REGRESSION', '/', `${metric} vs median`, `${metric} ${cur} ms is over ${LIMITS.p95Factor}x the rolling median ${base} ms (${med.runs} runs)`, { metric, current: cur, median: base, runs: med.runs }));
  }
  return out;
}

/// Markdown table: metric, this run, rolling median, delta.
export function renderPerfMarkdown(perfSummary, perfHistory = []) {
  const med = computeRollingMedian(perfHistory);
  const ms = (v) => (Number.isFinite(v) ? `${Math.round(v)} ms` : '-');
  const delta = (cur, base) => (Number.isFinite(cur) && Number.isFinite(base) && base > 0 ? `${cur >= base ? '+' : ''}${Math.round(((cur - base) / base) * 100)}%` : '-');
  const s = perfSummary ?? summarizePerf({});
  const rows = [
    ['cold boot', s.bootMs, med.bootMs],
    ['route nav p50', s.nav.p50, null], ['route nav p95', s.nav.p95, med.navP95], ['route nav max', s.nav.max, null],
    ['hard reload p50', s.reload.p50, null], ['hard reload p95', s.reload.p95, med.reloadP95], ['hard reload max', s.reload.max, null],
    ['action p50', s.action.p50, null], ['action p95', s.action.p95, med.actionP95], ['action max', s.action.max, null],
  ];
  const lines = [
    `### Sentinel performance (rolling median over ${med.runs} run(s))`, '',
    '| metric | this run | rolling median | delta |', '|---|---|---|---|',
    ...rows.map(([k, cur, base]) => `| ${k} | ${ms(cur)} | ${ms(base)} | ${delta(cur, base)} |`),
    `| long tasks | ${s.longTasks.count} (max ${ms(s.longTasks.maxMs)}) | - | - |`,
    `| network | ${s.network.requests} requests, ${(s.network.bytes / 1024 / 1024).toFixed(2)} MB | - | - |`,
    `| JS heap | ${Number.isFinite(s.heapBytes) ? `${(s.heapBytes / 1024 / 1024).toFixed(1)} MB` : '-'} | - | - |`,
  ];
  const slow = s.nav.slowest ?? [];
  if (slow.length) lines.push('', `Slowest routes: ${slow.map((x) => `\`${x.route}\` ${ms(x.ms)}`).join(', ')}`);
  return lines.join('\n') + '\n';
}
