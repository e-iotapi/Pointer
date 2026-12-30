#!/usr/bin/env node
// Root-cause classifier for Playwright runs: reads the JSON reporter output (plus the console-errors,
// page-errors and failed-network attachments of specs/diagnostics.mjs) and puts every failure in one of
// ACTUAL_APP_BUG | UI_DRIFT | INFRA_FLAKE | TEST_DEFECT.
// Usage: node tools/e2e/classify.mjs --in <results.json> [--markdown] [--json]
import { existsSync, readFileSync } from 'node:fs';
import { pathToFileURL } from 'node:url';

export const CATEGORIES = ['ACTUAL_APP_BUG', 'UI_DRIFT', 'INFRA_FLAKE', 'TEST_DEFECT'];

const INFRA_RE = [
  /net::ERR_(CONNECTION_REFUSED|CONNECTION_RESET|NAME_NOT_RESOLVED|INTERNET_DISCONNECTED|TIMED_OUT|NETWORK_CHANGED)/,
  /ECONNREFUSED|ECONNRESET|EAI_AGAIN|socket hang up/,
  /browserType\.launch|Executable doesn't exist|Browser closed|browser has been closed|Target (page, context or browser )?(has been )?closed/i,
  /webServer|Process from config\.webServer|Timed out waiting \d+ms from config\.webServer/,
  /emulator.*(not running|unreachable)|Could not reach Cloud Firestore backend/i,
  /ENOSPC|out of memory|Worker process exited unexpectedly/i,
];
const TEST_DEFECT_RE = [
  /\b(SyntaxError|ReferenceError)\b/,
  /is not a function|is not defined|Cannot find module|Cannot read propert(y|ies) of (undefined|null)/,
  /is not mapped in tools\/e2e\/route_params\.json|needs a Firestore lookup/,
  /fixture .* (not found|unknown)|test\.(extend|use)\(\) .* error/i,
  /strict mode violation/,
];
const APP_TEXT_RE = [
  /found error text|shows the not-found page|shows the sign-in screen|rendered no visible text|a redirect away\?/,
  /PERMISSION_DENIED|FAILED_PRECONDITION|INVALID_ARGUMENT|Missing or insufficient permissions/,
  /RenderFlex overflowed|Null check operator|LateInitializationError|NoSuchMethodError|Bad state:|AssertionError/,
  /uncaught page errors|console errors|failed first-party requests/,
];
const LOCATOR_RE = /waiting for (getBy|locator)|element\(s\) not found|toBeVisible|toHaveText|toContainText|toHaveCount|Locator expected/;

const decode = (a) => {
  try {
    if (a.body != null) return JSON.parse(Buffer.from(a.body, 'base64').toString('utf8'));
    if (a.path && existsSync(a.path)) return JSON.parse(readFileSync(a.path, 'utf8'));
  } catch { /* not JSON: ignore */ }
  return [];
};

/// Flattens a Playwright JSON report to one entry per failed test:
/// { title, file, project, status, message, stack, diag: { consoleErrors, pageErrors, failedRequests } }.
export function collectFailures(report) {
  const out = [];
  const walk = (suite, trail) => {
    for (const s of suite.suites ?? []) walk(s, [...trail, s.title].filter(Boolean));
    for (const spec of suite.specs ?? []) for (const t of spec.tests ?? []) {
      if (t.status === 'expected' || t.status === 'skipped') continue;
      const results = t.results ?? [];
      const last = results.at(-1) ?? {};
      const errs = [last.error, ...(last.errors ?? [])].filter(Boolean);
      const diag = { consoleErrors: [], pageErrors: [], failedRequests: [] };
      for (const a of last.attachments ?? []) {
        if (a.name === 'console-errors') diag.consoleErrors.push(...decode(a));
        if (a.name === 'page-errors') diag.pageErrors.push(...decode(a));
        if (a.name === 'failed-network') diag.failedRequests.push(...decode(a));
      }
      out.push({
        title: [...trail, spec.title].join(' › '),
        file: spec.file ?? suite.file ?? '',
        project: t.projectName ?? '',
        status: t.status, // unexpected | flaky
        message: errs.map((e) => e.message ?? '').join('\n').replace(/\u001b\[[0-9;]*m/g, ''),
        stack: errs.map((e) => e.stack ?? '').join('\n').replace(/\u001b\[[0-9;]*m/g, ''),
        diag,
      });
    }
  };
  walk(report, []);
  return out;
}

const first = (res, text) => res.find((re) => re.test(text));

/// { category, reason } for one failure from collectFailures().
export function classifyFailure(f) {
  const text = `${f.message}\n${f.stack}`;
  const { consoleErrors = [], pageErrors = [], failedRequests = [] } = f.diag ?? {};
  if (f.status === 'flaky') return { category: 'INFRA_FLAKE', reason: 'passed on retry' };
  let m = first(INFRA_RE, text);
  if (m) return { category: 'INFRA_FLAKE', reason: `environment: ${text.match(m)[0]}` };
  if (failedRequests.length && failedRequests.every((r) => r.status === 0) && !pageErrors.length)
    return { category: 'INFRA_FLAKE', reason: `requests never completed: ${failedRequests[0].url}` };
  // An error thrown by the spec's own code (stack top in a .spec.mjs/helper, not an expect) is the test's fault.
  m = first(TEST_DEFECT_RE, text);
  if (m && !pageErrors.length) return { category: 'TEST_DEFECT', reason: `test code: ${text.match(m)[0]}` };
  if (pageErrors.length) return { category: 'ACTUAL_APP_BUG', reason: `uncaught page error: ${pageErrors[0].message.split('\n')[0].slice(0, 120)}` };
  const server = failedRequests.find((r) => r.status >= 500 || r.status === 403);
  if (server) return { category: 'ACTUAL_APP_BUG', reason: `first-party ${server.status}: ${server.url.slice(0, 100)}` };
  if (consoleErrors.length) return { category: 'ACTUAL_APP_BUG', reason: `console error: ${consoleErrors[0].text.split('\n')[0].slice(0, 120)}` };
  m = first(APP_TEXT_RE, text);
  if (m) return { category: 'ACTUAL_APP_BUG', reason: `app state: ${text.match(m)[0]}` };
  if (/toHaveURL|ended on/.test(text)) return { category: 'ACTUAL_APP_BUG', reason: 'landed on the wrong route' };
  if (LOCATOR_RE.test(text) || /Test timeout of \d+ms exceeded/.test(text))
    return { category: 'UI_DRIFT', reason: `control or text not found: ${(text.match(/(getBy\w+\([^)]*\)|locator\([^)]*\))/) ?? ['(no locator)'])[0].slice(0, 100)}` };
  if (/\bexpect\(/.test(text)) return { category: 'ACTUAL_APP_BUG', reason: 'assertion failed with a clean console' };
  return { category: 'TEST_DEFECT', reason: `unrecognised failure: ${f.message.split('\n')[0].slice(0, 100)}` };
}

export function classifyReport(report) {
  return collectFailures(report).map((f) => ({ ...f, ...classifyFailure(f) }));
}

export function renderMarkdown(rows) {
  if (!rows.length) return '**e2e classify:** no failures.\n';
  const counts = CATEGORIES.map((c) => `${c} ${rows.filter((r) => r.category === c).length}`).join(' · ');
  const esc = (s) => String(s).replace(/\|/g, '\\|').replace(/\n/g, ' ');
  return [
    `**e2e classify:** ${rows.length} failure(s): ${counts}`,
    '',
    '| category | test | reason |',
    '|---|---|---|',
    ...rows.map((r) => `| ${r.category} | ${esc(`${r.file ? `${r.file}: ` : ''}${r.title}`)} | ${esc(r.reason)} |`),
  ].join('\n') + '\n';
}

function main(args) {
  const i = args.indexOf('--in');
  if (i < 0 || !args[i + 1]) { console.error('usage: node tools/e2e/classify.mjs --in <results.json> [--markdown] [--json]'); return 2; }
  const rows = classifyReport(JSON.parse(readFileSync(args[i + 1], 'utf8')));
  if (args.includes('--json')) console.log(JSON.stringify(rows.map(({ diag, stack, ...r }) => r), null, 2));
  else if (args.includes('--markdown')) process.stdout.write(renderMarkdown(rows));
  else for (const r of rows) console.log(`${r.category.padEnd(15)} ${r.title}  (${r.reason})`);
  if (!rows.length && !args.includes('--json') && !args.includes('--markdown')) console.log('e2e classify: no failures');
  return 0;
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) process.exitCode = main(process.argv.slice(2));
