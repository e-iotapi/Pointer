#!/usr/bin/env node
// Extracts ground-truth repo facts into build/state/inventory.json.
// Usage (repo root): node tools/state/inventory.mjs [--no-remote]
import { execFileSync } from 'node:child_process';
import { readFileSync, mkdirSync, writeFileSync, existsSync } from 'node:fs';
import path from 'node:path';
import { pathToFileURL } from 'node:url';

const LEGACY = new Set([
  'lib/main.dart', 'lib/home_page.dart', 'lib/script.dart', 'lib/course.dart',
  'lib/mastercourselist.dart', 'lib/sync.dart', 'lib/features/settings/settings_page.dart',
]);

// ---------- pure helpers (exported for tests) ----------

export function layerOf(p) {
  if (LEGACY.has(p)) return 'legacy';
  for (const l of ['core', 'shared', 'app', 'admin']) if (p.startsWith(`lib/${l}/`)) return l;
  const m = p.match(/^lib\/features\/([^/]+)\//);
  return m ? `feature:${m[1]}` : 'other';
}

// Resolve a Dart import/export/part target to a repo path in `known`, else null.
export function resolveImport(from, target, known) {
  let r;
  if (target.startsWith('package:cgpa_calculator/')) r = 'lib/' + target.slice('package:cgpa_calculator/'.length);
  else if (/^(dart|package):/.test(target)) return null;
  else r = path.posix.normalize(path.posix.join(path.posix.dirname(from), target));
  return known.has(r) ? r : null;
}

export function parseImports(from, src, known) {
  const out = new Set();
  for (const m of src.matchAll(/^\s*(?:import|export|part)\s+['"]([^'"]+)['"]/gm)) {
    const r = resolveImport(from, m[1], known);
    if (r) out.add(r);
  }
  return [...out].sort();
}

// Tarjan SCC, iterative. graph: Map<node, string[]>. Returns SCCs of size>1, sorted.
export function sccs(graph) {
  let idx = 0;
  const index = new Map(), low = new Map(), on = new Set(), stack = [], out = [];
  for (const root of [...graph.keys()].sort()) {
    if (index.has(root)) continue;
    const work = [[root, 0]];
    index.set(root, idx); low.set(root, idx++); stack.push(root); on.add(root);
    while (work.length) {
      const top = work[work.length - 1];
      const [v] = top;
      const next = (graph.get(v) || [])[top[1]++];
      if (next !== undefined) {
        if (!graph.has(next)) continue;
        if (!index.has(next)) {
          index.set(next, idx); low.set(next, idx++); stack.push(next); on.add(next);
          work.push([next, 0]);
        } else if (on.has(next)) low.set(v, Math.min(low.get(v), index.get(next)));
        continue;
      }
      work.pop();
      if (work.length) {
        const p = work[work.length - 1][0];
        low.set(p, Math.min(low.get(p), low.get(v)));
      }
      if (low.get(v) === index.get(v)) {
        const comp = [];
        let w;
        do { w = stack.pop(); on.delete(w); comp.push(w); } while (w !== v);
        if (comp.length > 1) out.push(comp.sort());
      }
    }
  }
  return out.sort((a, b) => a[0].localeCompare(b[0]));
}

const REF_RE = /(?<![\w./-])((?:lib|test|tools|server|agent_instructions|agent_toolchains|docs|landing|functions|assets|test_env|\.github)\/[^\s`'"()<>\[\]|,;]*)/g;
const PLACEHOLDER = /(^|\/)(x|y|foo|bar|baz|name|path|file|example|some_[a-z_]+|my_[a-z_]+)(\.[a-z]+)?(\/|$)/;

// Candidate repo-path references in markdown text (placeholders/globs skipped, punctuation stripped).
export function extractRefs(text) {
  const out = new Set();
  for (const m of text.matchAll(REF_RE)) {
    let t = m[1];
    if (/[*<>{$]/.test(t)) continue;
    const trail = /[.:!?'"*_]+$/;
    t = t.replace(/[#?].*$/, '').replace(trail, '').replace(/:\d+(-\d+)?$/, '').replace(trail, '');
    if (!t || t.endsWith('...') || t.includes('..') || PLACEHOLDER.test(t)) continue;
    if (/^[a-z_]+\/$/.test(t)) continue; // bare top-level dir mention
    out.add(t);
  }
  return [...out].sort();
}

// Refs that are neither tracked files nor tracked dirs nor ignored.
export function filterDangling(refs, files, dirs, ignored) {
  return refs.filter((r) => {
    const bare = r.replace(/\/$/, '');
    return !files.has(bare) && !dirs.has(bare) && !ignored.has(r) && !ignored.has(bare);
  });
}

// ---------- git / fs ----------

const sh = (cmd, args, input) =>
  execFileSync(cmd, args, { encoding: 'utf8', input, maxBuffer: 1 << 28, stdio: ['pipe', 'pipe', 'ignore'] });
const lines = (s) => s.split('\n').filter(Boolean);
const read = (p) => readFileSync(p, 'utf8');
const lineOf = (src, idx) => src.slice(0, idx).split('\n').length;
const uniqSort = (a) => [...new Set(a)].sort();

function allMatches(files, re, pick) {
  const out = [];
  for (const f of files) {
    const src = read(f);
    for (const m of src.matchAll(re)) out.push({ ...pick(m, src, f), file: f, line: lineOf(src, m.index) });
  }
  return out;
}
const byLoc = (a, b) => (a.file + ':' + String(a.line).padStart(6, '0')).localeCompare(b.file + ':' + String(b.line).padStart(6, '0'));

// ---------- sections ----------

function dartSection(files) {
  const dart = files.filter((f) => f.startsWith('lib/') && f.endsWith('.dart'));
  const known = new Set(dart);
  const info = dart.map((p) => {
    const src = read(p);
    return { path: p, lines: src.split('\n').length, layer: layerOf(p), imports: parseImports(p, src, known), src };
  });
  const graph = new Map(info.map((i) => [i.path, i.imports]));
  const layer = new Map(info.map((i) => [i.path, i.layer]));
  const comps = sccs(graph);
  let fa = 0, af = 0, ff = 0;
  for (const i of info) for (const t of i.imports) {
    const a = i.layer, b = layer.get(t);
    if (a.startsWith('feature:') && b === 'admin') fa++;
    if (a === 'admin' && b.startsWith('feature:')) af++;
    if (a.startsWith('feature:') && b.startsWith('feature:') && a !== b) ff++;
  }
  const hive = info.filter((i) => i.layer !== 'core' && i.src.split('\n').some((l) => !l.trim().startsWith('//') && /\bHive\./.test(l))).map((i) => i.path);
  const script = info.filter((i) => i.imports.includes('lib/script.dart')).map((i) => i.path);
  return {
    dart: info.map(({ path, lines, layer, imports }) => ({ path, lines, layer, imports })),
    dart_summary: {
      largest_scc: Math.max(0, ...comps.map((c) => c.length)),
      sccs: comps.map((members) => ({ size: members.length, members })),
      edges: { feature_to_admin: fa, admin_to_feature: af, feature_to_other_feature: ff },
      non_core_hive: { files: hive.length, list: hive.sort() },
      imports_script_dart: { files: script.length, list: script.sort() },
    },
  };
}

function routeConsts() {
  const m = new Map();
  if (!existsSync('lib/app/routes.dart')) return m;
  for (const x of read('lib/app/routes.dart').matchAll(/static const (?:String )?(\w+)\s*=\s*'([^']*)'/g)) m.set(x[1], x[2]);
  return m;
}

function routesSection(files) {
  const consts = routeConsts();
  const rf = files.filter((f) => f === 'lib/app/router.dart' || f === 'lib/app/features.dart' || /^lib\/.*_module\.dart$/.test(f));
  return allMatches(rf, /GoRoute\(\s*(?:name:[^,]+,\s*)?path:\s*([^,)\n]+)/g, (m) => {
    const e = m[1].trim();
    const lit = e.match(/^'([^']*)'$/);
    const c = e.match(/^Routes\.(\w+)$/);
    return { path: lit ? lit[1] : c && consts.has(c[1]) ? consts.get(c[1]) : `?${e}` };
  }).sort(byLoc);
}

function hiveSection(files) {
  const dart = files.filter((f) => f.startsWith('lib/') && f.endsWith('.dart'));
  return allMatches(dart, /Hive\.(openBox|openLazyBox|box|lazyBox)(?:<[^>]*>)?\(\s*([^,)\n]+)/g, (m, src) => {
    const e = m[2].trim();
    const lit = e.match(/^'([^']*)'$/);
    let name = lit ? lit[1] : null;
    if (!name) {
      const c = src.match(new RegExp(`(?:const|final)\\s+(?:String\\s+)?${e.replace(/\W/g, '')}\\s*=\\s*'([^']*)'`));
      name = c ? c[1] : `?${e}`;
    }
    return { name, kind: m[1] };
  }).sort(byLoc);
}

function collectionsSection(files) {
  const srcs = files.filter((f) => (f.startsWith('lib/') && f.endsWith('.dart')) || (f.startsWith('server/src/') && f.endsWith('.ts')));
  const hits = allMatches(srcs, /\.?\b(collection|doc)\(\s*(['"`])([^'"`$]+)\2/g, (m) => ({ kind: m[1], name: m[3] }));
  const g = new Map();
  for (const h of hits) {
    const k = `${h.kind}:${h.name}`;
    if (!g.has(k)) g.set(k, { kind: h.kind, name: h.name, files: new Set() });
    g.get(k).files.add(h.file);
  }
  return [...g.values()].map((v) => ({ ...v, files: [...v.files].sort() }))
    .sort((a, b) => (a.kind + a.name).localeCompare(b.kind + b.name));
}

function rulesSection(files) {
  const rf = files.filter((f) => f === 'firestore.rules' || /^firestore\/rules\/.*\.rules$/.test(f));
  const matches = [], functions = [];
  for (const f of rf) {
    let depth = 0;
    const stack = []; // depths at which a match block opened
    read(f).split('\n').forEach((raw, i) => {
      const l = raw.replace(/\/\/.*$/, '');
      const m = l.match(/^\s*match\s+(\/\S*)/);
      if (m) matches.push({ file: f, line: i + 1, path: m[1], depth: stack.length });
      const fn = l.match(/^\s*function\s+(\w+)\s*\(/);
      if (fn) functions.push({ file: f, line: i + 1, name: fn[1] });
      for (const ch of l) {
        if (ch === '{') { depth++; if (m && !stack.includes(depth)) stack.push(depth); }
        else if (ch === '}') { if (stack[stack.length - 1] === depth) stack.pop(); depth--; }
      }
    });
  }
  return { matches, functions };
}

function capabilitiesSection() {
  const f = 'lib/core/roles/capabilities.dart';
  if (!existsSync(f)) return { roles: [], capabilities: [] };
  const src = read(f);
  const body = src.match(/enum Capability \{([\s\S]*?)\n\}/);
  // enum entries: `  name(` at 2-space indent
  const caps = body ? [...body[1].matchAll(/^  (\w+)\(/gm)].map((m) => m[1]) : [];
  const roles = (src.match(/enum Role \{([^}]*)\}/) || [, ''])[1].split(',').map((s) => s.trim()).filter(Boolean);
  return { roles, capabilities: caps };
}

function workerSection(files) {
  const ts = files.filter((f) => f.startsWith('server/src/') && f.endsWith('.ts'));
  const out = [];
  for (const f of ts) read(f).split('\n').forEach((l, i) => {
    if (/pathname|upgrade/i.test(l) && !l.trim().startsWith('//')) out.push({ file: f, line: i + 1, text: l.trim().slice(0, 200) });
  });
  return out.sort(byLoc);
}

const TOOL_EXT = /\.(mjs|js|py|sh|ts)$/;
const TEST_RE = /(\.test\.|_test\.|\.spec\.|\/test\/|\/tests\/|\/__tests__\/)/;
// Files that `from` pulls in: JS/TS relative imports, Python sibling imports,
// and script-file tokens in package.json "scripts" (resolved from its dir or root).
export function implicitDeps(from, src, known) {
  const out = new Set();
  const dir = path.posix.dirname(from);
  const add = (rel) => {
    const r = path.posix.normalize(path.posix.join(dir, rel));
    for (const c of [r, `${r}.mjs`, `${r}.js`, `${r}.ts`, `${r}/index.js`, `${r}/index.mjs`]) if (known.has(c)) out.add(c);
  };
  if (/\.(mjs|js|ts)$/.test(from)) {
    for (const m of src.matchAll(/(?:from\s*|import\s*\(\s*|require\(\s*|import\s+)['"](\.{1,2}\/[^'"]+)['"]/g)) add(m[1]);
  } else if (from.endsWith('.py')) {
    for (const m of src.matchAll(/^\s*(?:from\s+(\w+)\s+import|import\s+(\w+))/gm)) {
      const c = path.posix.join(dir, `${m[1] || m[2]}.py`);
      if (known.has(c) && c !== from) out.add(c);
    }
  } else if (from.endsWith('package.json')) {
    let scripts = {};
    try { scripts = JSON.parse(src).scripts || {}; } catch { /* bad json */ }
    for (const v of Object.values(scripts)) for (const t of String(v).split(/[\s=]+/)) {
      if (!/\.(mjs|js|py|sh|ts)$/.test(t)) continue;
      for (const base of [dir, '.']) {
        const c = path.posix.normalize(path.posix.join(base, t));
        if (known.has(c)) out.add(c);
      }
    }
  }
  return out;
}

function toolsSection(files) {
  const tools = files.filter((f) => /^(tools|agent_toolchains)\//.test(f) && TOOL_EXT.test(f)
    && !/node_modules|\/fixtures?\//.test(f) && !TEST_RE.test(f));
  const text = new Map();
  for (const f of files) {
    if (/\.(png|jpe?g|webp|ico|woff2?|ttf|otf|zip|pdf|mp4|gif|lock|jpeg)$/i.test(f)) continue;
    try { const s = read(f); if (s.length < 2_000_000) text.set(f, s); } catch { /* skip */ }
  }
  const known = new Set(files);
  const used = new Map(); // target -> importers
  for (const [f, src] of text) for (const d of implicitDeps(f, src, known)) {
    if (!used.has(d)) used.set(d, []);
    used.get(d).push(f);
  }
  return tools.map((t) => {
    const needles = [t, path.posix.join(path.posix.basename(path.posix.dirname(t)), path.posix.basename(t))];
    const mentions = uniqSort([...text].filter(([f, s]) => f !== t && needles.some((n) => s.includes(n))).map(([f]) => f)
      .concat((used.get(t) || []).filter((f) => f !== t)));
    const callers = mentions.filter((f) => !TEST_RE.test(f)).sort();
    const has_test = mentions.some((f) => TEST_RE.test(f))
      || files.some((f) => f !== t && TEST_RE.test(f) && f.startsWith(t.replace(/\.[^.]+$/, '')));
    return { path: t, callers, has_test, orphan: callers.length === 0 && !has_test };
  }).sort((a, b) => a.path.localeCompare(b.path));
}

function workflowsSection(files) {
  return files.filter((f) => /^\.github\/workflows\/[^/]+\.ya?ml$/.test(f)).map((file) => {
    const ls = read(file).split('\n');
    const name = (ls.find((l) => /^name:/.test(l)) || '').replace(/^name:\s*/, '').replace(/^['"]|['"]$/g, '') || null;
    const section = (key) => {
      const s = ls.findIndex((l) => new RegExp(`^${key}:`).test(l));
      if (s < 0) return [];
      let e = s + 1;
      while (e < ls.length && (!ls[e] || /^\s|^#/.test(ls[e]))) e++;
      return ls.slice(s, e);
    };
    const on = section('"?on"?|true'); // `on` may be quoted
    const triggers = [];
    let cur = null;
    for (const l of on.slice(1)) {
      const k = l.match(/^  (\w[\w-]*):\s*(.*)$/);
      if (k) { cur = k[1]; triggers.push(cur); }
      const b = l.match(/branches:\s*\[([^\]]*)\]/);
      if (b && cur) b[1].split(',').forEach((x) => triggers.push(`${cur}:${x.trim()}`));
      const b2 = l.match(/^\s+- ['"]?([\w./*-]+)['"]?\s*$/);
      if (b2 && cur && /branches/.test(on[on.indexOf(l) - 1] || '')) triggers.push(`${cur}:${b2[1]}`);
    }
    if (on[0] && /^"?on"?:\s*\[/.test(on[0])) on[0].replace(/^[^[]*\[|\].*$/g, '').split(',').forEach((x) => triggers.push(x.trim()));
    const jobs = section('jobs').slice(1).map((l) => l.match(/^  (\w[\w-]*):\s*$/)).filter(Boolean).map((m) => m[1]);
    let flutter = null, saw = false;
    ls.forEach((l, i) => {
      if (/subosito\/flutter-action/.test(l)) {
        saw = true;
        const v = ls.slice(i, i + 12).map((x) => x.match(/flutter-version:\s*['"]?([^'"\s#]+)/)).find(Boolean);
        if (v) flutter = v[1];
      }
    });
    return { file, name, triggers: uniqSort(triggers), jobs: uniqSort(jobs), flutter_version: saw ? flutter : null };
  }).sort((a, b) => a.file.localeCompare(b.file));
}

function docsSection(files) {
  const md = files.filter((f) => f.endsWith('.md'));
  const fileSet = new Set(files);
  const dirs = new Set();
  for (const f of files) { let d = path.posix.dirname(f); while (d !== '.' && !dirs.has(d)) { dirs.add(d); d = path.posix.dirname(d); } }
  const refsByDoc = md.map((p) => [p, extractRefs(read(p))]);
  const cand = uniqSort(refsByDoc.flatMap(([, r]) => r).filter((r) => !fileSet.has(r.replace(/\/$/, '')) && !dirs.has(r.replace(/\/$/, ''))));
  const ignored = new Set(cand.length ? lines(sh('git', ['check-ignore', '--stdin'], cand.join('\n') + '\n').toString()) : []);
  return refsByDoc.map(([p, refs]) => ({
    path: p,
    lines: read(p).split('\n').length,
    last_commit: sh('git', ['log', '-1', '--format=%cs', '--', p]).trim(),
    dangling: filterDangling(refs, fileSet, dirs, ignored),
  })).sort((a, b) => a.path.localeCompare(b.path));
}

function branchesSection(remote) {
  const bs = ['pointer-dev', 'pointer-beta', 'master'];
  const remoteSha = {};
  if (remote) {
    try {
      for (const l of lines(execFileSync('git', ['ls-remote', '--heads', 'origin', ...bs], { encoding: 'utf8', timeout: 15000, stdio: ['ignore', 'pipe', 'ignore'] }))) {
        const [sha, ref] = l.split('\t');
        remoteSha[ref.replace('refs/heads/', '')] = sha;
      }
    } catch { /* offline: leave empty */ }
  }
  return bs.map((branch) => {
    let local = null;
    try { const [sha, date] = sh('git', ['log', '-1', '--format=%H %cs', `origin/${branch}`]).trim().split(' '); local = { sha, date }; } catch { /* no ref */ }
    return { branch, remote_sha: remoteSha[branch] || null, origin_ref: local };
  });
}

export function buildInventory({ remote = true } = {}) {
  const files = lines(sh('git', ['ls-files'])).filter((f) => existsSync(f)).sort();
  const d = dartSection(files);
  const [sha, date] = sh('git', ['log', '-1', '--format=%H %cs']).trim().split(' ');
  return {
    dart: d.dart,
    dart_summary: d.dart_summary,
    routes: routesSection(files),
    hive_boxes: hiveSection(files),
    collections: collectionsSection(files),
    rules: rulesSection(files),
    capabilities: capabilitiesSection(),
    worker: workerSection(files),
    tools: toolsSection(files),
    workflows: workflowsSection(files),
    docs: docsSection(files),
    branches: branchesSection(remote),
    generated_at: { sha, date },
  };
}

function main() {
  const inv = buildInventory({ remote: !process.argv.includes('--no-remote') });
  mkdirSync('build/state', { recursive: true });
  writeFileSync('build/state/inventory.json', JSON.stringify(inv, null, 2) + '\n');
  const s = inv.dart_summary;
  console.log(`inventory @ ${inv.generated_at.sha.slice(0, 8)} ${inv.generated_at.date}`);
  console.log(`dart files: ${inv.dart.length}  cycles: ${s.sccs.length} (sizes ${s.sccs.map((c) => c.size).sort((a, b) => a - b).join(',')}; largest ${s.largest_scc})  non-core Hive files: ${s.non_core_hive.files}  script.dart importers: ${s.imports_script_dart.files}`);
  console.log(`edges: feature->admin ${s.edges.feature_to_admin}, admin->feature ${s.edges.admin_to_feature}, feature->feature ${s.edges.feature_to_other_feature}`);
  console.log(`routes: ${inv.routes.length}  hive boxes: ${inv.hive_boxes.length}  collections: ${inv.collections.length}`);
  console.log(`rules: ${inv.rules.matches.length} matches, ${inv.rules.functions.length} functions  capabilities: ${inv.capabilities.capabilities.length}`);
  console.log(`worker lines: ${inv.worker.length}  tools: ${inv.tools.length} (orphans ${inv.tools.filter((t) => t.orphan).length})  workflows: ${inv.workflows.length}`);
  console.log(`docs: ${inv.docs.length} (dangling refs ${inv.docs.reduce((n, d) => n + d.dangling.length, 0)})`);
  console.log('wrote build/state/inventory.json');
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) main();
