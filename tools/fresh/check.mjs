#!/usr/bin/env node
// Freshness checks: doc references, covers, size caps, co-change, debt tags.
// Usage (repo root): node tools/fresh/check.mjs [--staged] [--base <ref>] [--warn-cochange] [--message-file <f>]
import { readFileSync } from 'node:fs';
import path from 'node:path';
import { pathToFileURL } from 'node:url';
import { extractRefs, filterDangling } from '../state/inventory.mjs';
import { sh, lines, tracked, read, lineCount, config, matches, coversOf } from './common.mjs';

const URL_RE = /https:\/\/github\.com\/e-iotapi\/Pointer\/(?:blob|tree)\/[^/\s]+\/([^\s)`>\]"']+)/g;
const EXEMPT = /^(build|graphify-out)\//;
const CODE = /^(lib|test|server\/src|tools|agent_toolchains|\.github|functions|demo|contracts)\/.*\.(dart|ts|js|mjs|py|sh|ya?ml|toml)$|^landing\/.*\.(html|js|css)$|^(firestore\.rules|pointer\.toml|ratchet\.toml|debts\.toml)$|^\.githooks\/[^.\/]+$/;

// Comment text of a code file, as [{line, text}].
export function commentsOf(file, text) {
  const hash = /\.(py|sh|ya?ml|toml)$|^\.githooks\//.test(file);
  const out = [];
  text.split('\n').forEach((l, i) => {
    const m = hash ? l.match(/(?:^|\s)#(.*)$/) : l.match(/(?<![:\w/])\/\/(.*)$/) || l.match(/^\s*(?:\/\*+|\*)\s?(.*)$/);
    if (m) out.push({ line: i + 1, text: m[1] });
  });
  return out;
}

// Every repo path a text mentions, as [{line, ref}]. github.com blob URLs resolve to their path.
export function refsIn(text) {
  const out = [];
  text.split('\n').forEach((l, i) => {
    for (const m of l.matchAll(URL_RE)) out.push({ line: i + 1, ref: m[1].replace(/[#?].*$/, '').replace(/[.,;:]+$/, '') });
    for (const ref of extractRefs(l.replace(URL_RE, ''))) out.push({ line: i + 1, ref });
  });
  return out;
}

// files: Map path -> text. Returns [{file, line, ref}] mentioning nothing tracked or ignored.
export function danglingIn(files, trackedFiles, ignoredOf) {
  const fileSet = new Set(trackedFiles);
  const dirs = new Set();
  for (const f of trackedFiles) { let d = path.posix.dirname(f); while (d !== '.' && !dirs.has(d)) { dirs.add(d); d = path.posix.dirname(d); } }
  const all = [];
  for (const [file, text] of files) {
    if (EXEMPT.test(file)) continue;
    const src = file.endsWith('.md') ? refsIn(text) : commentsOf(file, text).flatMap((c) => refsIn(c.text).map((r) => ({ ...r, line: c.line })));
    for (const r of src) all.push({ file, ...r });
  }
  const missing = new Set(filterDangling([...new Set(all.map((r) => r.ref))], fileSet, dirs, new Set()));
  const ignored = new Set(ignoredOf([...missing]));
  return all.filter((r) => missing.has(r.ref) && !ignored.has(r.ref) && !ignored.has(r.ref.replace(/\/$/, '')));
}

export function coversProblems(topics, trackedFiles) {
  const out = [];
  for (const { file, covers } of topics) {
    if (!covers) { out.push(`${file}:1: no covers: front matter`); continue; }
    if (!covers.length) { out.push(`${file}:1: covers: is empty`); continue; }
    for (const g of covers) if (!trackedFiles.some((f) => matches([g], f))) out.push(`${file}:1: covers glob matches no tracked file: ${g}`);
  }
  return out;
}

export function sizeProblems(docs, caps) {
  const out = [];
  for (const [file, text] of docs) {
    const g = Object.keys(caps).find((k) => matches([k], file));
    if (g && lineCount(text) > caps[g]) out.push(`${file}:${caps[g] + 1}: ${lineCount(text)} lines, cap is ${caps[g]} (${g})`);
  }
  return out;
}

// `Docs-Unaffected: <topic file | NN> <reason of 10+ chars>` lines of commit messages -> Set of topic files they excuse.
// A trailer excuses only the topics it names (`03`, `03_roles_and_rules.md` or the full path; commas list several).
export function unaffectedTopics(messages, topicFiles) {
  const out = new Set();
  for (const m of messages.matchAll(/^Docs-Unaffected:\s*([^\s,]+(?:,[^\s,]+)*)\s+(\S.{9,})$/gm)) {
    for (const id of m[1].split(',')) for (const f of topicFiles) {
      const base = f.split('/').pop();
      if (id === f || id === base || id === base.slice(0, 2)) out.add(f);
    }
  }
  return out;
}

// changed: files in base..HEAD (the PR's final state). Each topic must be changed itself or named by a trailer.
export function coChangeProblems(changed, topics, messages) {
  const set = new Set(changed);
  const excused = unaffectedTopics(messages, topics.map((t) => t.file));
  const out = [];
  for (const { file, covers } of topics) {
    if (!covers || set.has(file) || excused.has(file)) continue;
    const hit = changed.filter((f) => f !== file && !/^docs\/topics\//.test(f) && matches(covers, f));
    if (hit.length) out.push(`${file}:1: covered file changed but topic did not: ${hit.slice(0, 3).join(', ')}${hit.length > 3 ? ` (+${hit.length - 3})` : ''}; update it or add "Docs-Unaffected: ${file.split('/').pop().slice(0, 2)} <reason>" to a commit message`);
  }
  return out;
}

// --warn-cochange: co-change problems print as warnings and do not fail the run.
export function routeCochange(problems, warn) {
  return warn ? { warnings: problems.map((l) => 'warning: ' + l), blocking: [] } : { warnings: [], blocking: problems };
}

export function debtProblems(docs, ids) {
  const known = new Set(ids);
  const out = [];
  for (const [file, text] of docs) text.split('\n').forEach((l, i) => {
    for (const m of l.matchAll(/\(debt:\s*([^)]+)\)/g)) for (const id of m[1].split(',').map((s) => s.trim())) {
      if (id !== 'ID' && !known.has(id)) out.push(`${file}:${i + 1}: unknown debt id ${id}`);
    }
  });
  return out;
}

function main() {
  const a = process.argv.slice(2);
  const arg = (k) => (a.includes(k) ? a[a.indexOf(k) + 1] : null);
  const staged = a.includes('--staged');
  const all = tracked();
  const stagedSet = staged ? new Set(lines(sh('git', ['diff', '--cached', '--name-only', '--diff-filter=ACM']))) : null;
  const scope = all.filter((f) => !stagedSet || stagedSet.has(f));
  const text = (f) => (staged ? sh('git', ['show', `:${f}`]) : read(f));
  const md = new Map(scope.filter((f) => f.endsWith('.md')).map((f) => [f, text(f)]));
  const code = new Map(scope.filter((f) => CODE.test(f)).map((f) => [f, text(f)]));
  const ignoredOf = (c) => (c.length ? lines(sh('git', ['check-ignore', '--stdin'], c.join('\n') + '\n')) : []);
  const out = [];

  for (const r of danglingIn(new Map([...md, ...code]), all, ignoredOf)) out.push(`${r.file}:${r.line}: path does not exist: ${r.ref}`);

  const topicFiles = all.filter((f) => /^docs\/topics\/[^/]+\.md$/.test(f));
  const topics = topicFiles.map((file) => ({ file, covers: coversOf(read(file)) }));
  if (!staged || topicFiles.some((f) => stagedSet.has(f))) out.push(...coversProblems(topics, all));

  const docsCfg = config('docs');
  const sized = new Map(scope.filter((f) => matches(Object.keys(docsCfg.caps), f)).map((f) => [f, text(f)]));
  out.push(...sizeProblems(sized, docsCfg.caps));

  const ids = config('debts').map((d) => d.id);
  out.push(...debtProblems(md, ids));

  const base = arg('--base');
  if (base) {
    const changed = lines(sh('git', ['diff', '--name-only', `${base}...HEAD`]));
    let msgs = sh('git', ['log', '--format=%B', `${base}..HEAD`]);
    const mf = arg('--message-file');
    if (mf) msgs += '\n' + readFileSync(mf, 'utf8');
    const { warnings, blocking } = routeCochange(coChangeProblems(changed, topics, msgs), a.includes('--warn-cochange'));
    if (warnings.length) console.log(warnings.join('\n'));
    out.push(...blocking);
  }

  if (out.length) { console.log(out.join('\n')); console.log(`${out.length} problem(s)`); process.exit(1); }
  console.log('fresh check: ok');
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) main();
