#!/usr/bin/env node
// Fills every <!-- gen:NAME -->...<!-- /gen:NAME --> block in tracked *.md from pointer.toml,
// the source files, or build/state/inventory.json. Hand facts live in docs/annotations.toml.
// Usage (repo root): node tools/fresh/gen.mjs [--check]
import { writeFileSync } from 'node:fs';
import { pathToFileURL } from 'node:url';
import { tracked, read, config } from './common.mjs';
import { buildInventory } from '../state/inventory.mjs';

const table = (head, rows) => [`| ${head.join(' | ')} |`, `|${head.map(() => '---').join('|')}|`, ...rows.map((r) => `| ${r.join(' | ')} |`)].join('\n');
const code = (s) => '`' + s + '`';
const bullets = (xs) => xs.map((x) => `- ${code(x)}`).join('\n');
const cap = (s) => s[0].toUpperCase() + s.slice(1);

// Keys of an annotation map must equal the keys found in code; returns problems.
// Annotations are optional: with `optional`, keys found in code but not annotated are not problems.
export function sameKeys(what, found, annotated, optional = false) {
  const f = new Set(found), a = new Set(annotated);
  return [
    ...(optional ? [] : [...f].filter((k) => !a.has(k))).map((k) => `${what}: ${k} found in code but missing from docs/annotations.toml`),
    ...[...a].filter((k) => !f.has(k)).map((k) => `${what}: ${k} annotated in docs/annotations.toml but not found in code`),
  ];
}

// `--dart-define` names read in Dart source: [{name, type, def}] (def null when no defaultValue).
export function definesIn(srcs) {
  const out = new Map();
  for (const src of srcs) for (const m of src.matchAll(/\b(String|bool|int)\.fromEnvironment\(\s*'(POINTER_\w+)'\s*(?:,\s*defaultValue:\s*([^,)]+?))?\s*,?\s*\)/g)) {
    out.set(m[2], { name: m[2], type: m[1], def: m[3] ? m[3].trim().replace(/^'(.*)'$/, '$1') : null });
  }
  return [...out.values()];
}

// The capability enum of lib/core/roles/capabilities.dart: [{key, owner, admin, president, cr, reach}].
export function capsIn(src) {
  const body = (src.match(/enum Capability \{([\s\S]*?)\n\}/) || [, ''])[1];
  return [...body.matchAll(/^  (\w+)\(([\s\S]*?)CapReach\.(\w+),?\s*\)/gm)].map((m) => {
    const s = [...m[2].matchAll(/'((?:[^'\\]|\\.)*)'/g)].map((x) => x[1]);
    return { key: m[1], owner: s[1], admin: s[2], president: s[3], cr: s[4], reach: m[3] };
  });
}

// Box names opened in lib/: literal names plus identifiers resolved through any `const X = 'name'` in lib/.
export function boxNames(inv, libSrcs) {
  const consts = new Map();
  for (const s of libSrcs) for (const m of s.matchAll(/^(?:const|final)\s+(?:String\s+)?(\w+)\s*=\s*'([^']*)'/gm)) consts.set(m[1], m[2]);
  const names = new Set();
  for (const b of inv.hive_boxes) {
    if (!b.name.startsWith('?')) names.add(b.name);
    else if (consts.has(b.name.slice(1))) names.add(consts.get(b.name.slice(1)));
  }
  return names;
}

// Route paths in the router that no annotation row names (rendered as rows with empty cells).
export function uncoveredRoutes(inv, routeRows) {
  const toks = routeRows.flatMap((r) => [...r.paths.matchAll(/`([^`]+)`/g)].map((m) => m[1].replace(/^\//, '')));
  const covered = (p) => toks.some((t) => t === p || t.endsWith('/' + p));
  return [...new Set(inv.routes.map((r) => r.path.replace(/^\//, '')).filter((p) => !p.startsWith('?')))]
    .filter((p) => p !== '' && !covered(p));
}

export function workflowProblems(inv, ann) {
  const out = sameKeys('workflows', inv.workflows.map((w) => w.file.split('/').pop()), Object.keys(ann));
  const need = { workflow_dispatch: /manual/, workflow_call: /workflow_call/, pull_request: /PR/ };
  for (const w of inv.workflows) {
    const a = ann[w.file.split('/').pop()];
    if (!a) continue;
    for (const t of w.triggers) {
      const [ev, br] = t.split(':');
      if (br ? !a.trigger.includes(br) : need[ev] && !need[ev].test(a.trigger)) out.push(`workflows: ${w.file} has trigger ${t}, its annotated trigger does not say so`);
    }
  }
  return out;
}

function makeGenerators() {
  let inv;
  const getInv = () => (inv ||= buildInventory({ remote: false }));
  const files = tracked();
  const lib = () => files.filter((f) => f.startsWith('lib/') && f.endsWith('.dart')).map(read);
  const docs = config('docs');
  const ann = docs.annotations;
  const probs = [];
  return {
    problems: probs,
    gens: {
      campuses: () => table(['Code', 'Label'], config('project.campuses').map((c) => [c, cap(c)])),
      toolchain: () => {
        const t = config('toolchain'), u = ann.toolchain.used;
        const ff = read('.github/workflows/deploy-staging.yml').match(/firebase-tools@(\d+)/);
        const dart = read('pubspec.yaml').match(/^\s*sdk:\s*(\^[\d.]+)/m);
        return table(['Tool', 'Version', 'Used for'], [
          ['Flutter', `${t.flutter} (Dart ${ann.toolchain.flutter_dart}; ${code('pubspec.yaml')} needs Dart ${code(dart[1])})`, u.flutter],
          ['Java', t.java, u.java],
          ['Node', t.node, u.node],
          ['firebase-tools', ff[1], u['firebase-tools']],
        ]);
      },
      commands: () => table(['Do', 'Command'], docs.commands.map((c) => [c.do, c.cmd])),
      dev_only: () => bullets(config('repo.dev_only')),
      legacy: () => bullets(config('repo.legacy')),
      forbidden: () => {
        const r = config('repo');
        return `Never commit these. The list is ${code('pointer.toml')} ${code('[repo].forbidden')}; ${code('commit.py')} refuses it, and ${code('.gitignore')} covers most of it.\n\n- Forbidden: ${r.forbidden.map(code).join(', ')}\n- Allowed exceptions: ${r.allowed.map(code).join(', ')}`;
      },
      defines: () => {
        const found = definesIn(lib());
        const a = ann.defines;
        probs.push(...sameKeys('defines', found.map((d) => d.name), Object.keys(a), true));
        return table(['Define', 'Type, default', 'Effect'], found.map((d) => [code(d.name), `${d.type}, ${d.def === null ? (d.type === 'bool' ? 'false' : 'empty') : code(d.def)}`, a[d.name] || '']));
      },
      capabilities: () => {
        const caps = capsIn(read('lib/core/roles/capabilities.dart'));
        const rowReach = { everywhere: 'everywhere', campus: 'campus', dept: 'dept' };
        return table(['Capability', 'Owner', 'Admin', 'President', 'CR', 'Reach'], caps.map((c) => [code(c.key), c.owner, c.admin, c.president, c.cr, rowReach[c.reach]]));
      },
      hive_boxes: () => {
        const a = ann.hive_boxes;
        const names = [...boxNames(getInv(), lib())];
        probs.push(...sameKeys('hive_boxes', names, Object.keys(a), true));
        const rows = [...Object.entries(a), ...names.filter((n) => !(n in a)).sort().map((n) => [n, {}])];
        return table(['Box', 'Kind', 'Synced', 'Cleared on sign-out'], rows.map(([n, v]) => [v.label || code(n), v.kind || '', v.synced || '', v.cleared || '']));
      },
      workflows: () => {
        const w = ann.workflows;
        probs.push(...workflowProblems(getInv(), w));
        return table(['Workflow', 'Trigger', 'Does'], Object.entries(w).map(([f, v]) => [code(f), v.trigger, v.does]));
      },
      tiers: () => {
        const sh = read('tools/qa/run.sh');
        const inRun = [...sh.matchAll(/\bhas (\d)\b/g)].map((m) => `T${m[1]}`);
        probs.push(...sameKeys('tiers', inRun, ann.tiers.map((t) => t.tier)));
        return table(['Tier', 'Name', 'Steps'], ann.tiers.map((t) => [t.tier, t.name, t.steps]));
      },
      routes: () => {
        const extra = uncoveredRoutes(getInv(), ann.routes).map((p) => ({ paths: code('/' + p), page: '', guard: '' }));
        return table(['Path', 'Page', 'Guard'], [...ann.routes, ...extra].map((r) => [r.paths, r.page, r.guard]));
      },
    },
  };
}

export const BLOCK = /(<!-- gen:(\w+) -->\n)([\s\S]*?)(\n<!-- \/gen:\2 -->)/g;

// Rewrites the blocks of one text. gens: name -> () => string. Unknown names are problems.
export function fill(text, gens, problems = [], file = '') {
  return text.replace(BLOCK, (all, open, name, _body, close) => {
    if (!gens[name]) { problems.push(`${file}:1: no generator for gen:${name}`); return all; }
    return open + gens[name]() + close;
  });
}

function main() {
  const check = process.argv.includes('--check');
  const { gens, problems } = makeGenerators();
  const stale = [];
  for (const f of tracked().filter((f) => f.endsWith('.md'))) {
    const src = read(f);
    if (!src.includes('<!-- gen:')) continue;
    const next = fill(src, gens, problems, f);
    if (next !== src) { stale.push(f); if (!check) writeFileSync(f, next); }
  }
  const out = [...problems, ...(check ? stale.map((f) => `${f}:1: gen block out of date; run node tools/fresh/gen.mjs`) : [])];
  if (out.length) { console.log([...new Set(out)].join('\n')); process.exit(1); }
  console.log(check ? 'gen --check: ok' : `gen: ${stale.length ? 'rewrote ' + stale.join(', ') : 'nothing to change'}`);
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) main();
