// Rules text against Dart and the contract: head marker paths, department keys,
// built-in capability defaults. No emulator; reads files only.
import { readFileSync, readdirSync, statSync } from 'node:fs';
import assert from 'node:assert/strict';
import { describe, test } from 'node:test';
import { fileURLToPath } from 'node:url';
import { DEFAULT_CAPS } from './helpers.mjs';

const read = (p) => readFileSync(new URL(`../../${p}`, import.meta.url), 'utf8');
const rules = read('firestore.rules').replace(/\/\/.*$/gm, '');
const uniq = (a) => [...new Set(a)].sort();
const diff = (a, b) => ({ onlyA: uniq(a).filter((x) => !b.includes(x)), onlyB: uniq(b).filter((x) => !a.includes(x)) });
function same(id, nameA, a, nameB, b) {
  const d = diff(a, b);
  assert.deepEqual([d.onlyA, d.onlyB], [[], []], `${id}: only in ${nameA}: ${JSON.stringify(d.onlyA)}; only in ${nameB}: ${JSON.stringify(d.onlyB)}`);
}
const quoted = (s) => [...s.matchAll(/'([^']*)'/g)].map((m) => m[1]);

// The text between the parens that open at s[i] ('('), split on top-level commas; strings are skipped.
function callArgs(s, i) {
  const args = [];
  let depth = 0, cur = '', q = null;
  for (let k = i; k < s.length; k++) {
    const c = s[k];
    if (q) { cur += c; if (c === q) q = null; continue; }
    if (c === "'" || c === '"') { q = c; cur += c; continue; }
    if (c === '(') { depth++; if (depth === 1) continue; }
    if (c === ')') { depth--; if (depth === 0) { args.push(cur.trim()); return args; } }
    if (c === ',' && depth === 1) { args.push(cur.trim()); cur = ''; continue; }
    cur += c;
  }
  throw new Error('unbalanced call');
}

describe('head marker paths', () => {
  const norm = (a) => {
    const lit = /^'([^']*)'$/.exec(a);
    if (lit) return lit[1];
    const pre = /^'([^']*\/)'\s*\+/.exec(a);
    assert.ok(pre, `unrecognised pathBumped path: ${a}`);
    return `${pre[1]}*`;
  };
  const fromRules = [];
  for (const m of rules.matchAll(/pathBumped\(/g)) {
    if (/function\s+$/.test(rules.slice(0, m.index))) continue;
    fromRules.push(norm(callArgs(rules, m.index + m[0].length - 1).at(-1)));
  }
  const dartSrc = read('lib/core/heads/paths.dart');
  const fromDart = [
    ...[...dartSrc.matchAll(/static const \w+ = '([^']+)';/g)].map((m) => m[1]),
    ...[...dartSrc.matchAll(/static String \w+\([^)]*\) => '([^'$]+)\/\$\w+';/g)].map((m) => `${m[1]}/*`),
  ];

  test('the paths the rules bump equal lib/core/heads/paths.dart', () => {
    same('heads', 'rules', fromRules, 'Dart', fromDart);
  });
  test('the fixed paths whose steps the head rule checks are every fixed path in Dart', () => {
    const fixed = [...rules.matchAll(/\('([^']+)' in m\)/g)].map((m) => m[1]);
    same('heads', 'rules', fixed, 'Dart', fromDart.filter((p) => !p.endsWith('/*')));
  });
  test('both parsers found the paths', () => {
    assert.ok(uniq(fromRules).length >= 15, `rules: ${uniq(fromRules).length}`);
    assert.ok(uniq(fromDart).length >= 15, `Dart: ${uniq(fromDart).length}`);
  });
  test('every bumpPath call in lib/ passes a Paths member', () => {
    const files = [];
    (function walk(d) {
      for (const f of readdirSync(new URL(`../../${d}`, import.meta.url))) {
        const p = `${d}/${f}`;
        if (statSync(new URL(`../../${p}`, import.meta.url)).isDirectory()) walk(p);
        else if (f.endsWith('.dart')) files.push(p);
      }
    })('lib');
    const bad = [];
    let calls = 0;
    for (const f of files) {
      if (f === 'lib/core/heads/heads.dart') continue;
      const src = read(f);
      for (const m of src.matchAll(/\bbumpPath(?:OnAllHeads)?\(/g)) {
        if (/^\s*\/\//.test(src.slice(src.lastIndexOf('\n', m.index) + 1))) continue;
        calls++;
        const last = callArgs(src, m.index + m[0].length - 1).at(-1);
        if (!/^Paths\./.test(last)) bad.push(`${f}:${src.slice(0, m.index).split('\n').length}: ${last}`);
      }
    }
    assert.ok(calls > 20, `found only ${calls} calls`);
    assert.deepEqual(bad, [], `raw marker paths: ${bad.join('; ')}`);
  });
});

describe('department keys (ROLE-21)', () => {
  const deptFn = rules.slice(rules.indexOf('function deptOf('));
  const pipes = [...deptFn.slice(0, deptFn.indexOf('\n    }\n')).matchAll(/'(\|[^']*\|)'/g)].map((m) => m[1].split('|').filter(Boolean));
  const [rAlias, rKeys] = [pipes[0], pipes[1]];
  const roles = read('lib/core/roles/roles.dart').replace(/\/\/.*$/gm, '');
  const body = roles.slice(roles.indexOf('const departments = <String'));
  const dKeys = [...body.slice(0, body.indexOf('\n};')).matchAll(/^  '(\w+)': \(name:/gm)].map((m) => m[1]);
  const dFn = roles.slice(roles.indexOf('String deptOf('));
  const dAlias = quoted(/const \{([^}]*)\}\.contains/.exec(dFn)[1]);

  test('key sets are equal and 16', () => {
    same('ROLE-21', 'rules', rKeys, 'Dart', dKeys);
    assert.equal(rKeys.length, 16);
    assert.equal(dKeys.length, 16);
  });
  test('aliases are equal; FIN is ECON on both sides', () => {
    same('ROLE-21', 'rules', rAlias, 'Dart', dAlias);
    assert.equal(rAlias.length, 4);
    assert.ok(deptFn.includes("p == 'FIN' ? 'ECON'"), 'rules: FIN special case');
    assert.ok(/p == 'FIN'\) return 'ECON'/.test(dFn), 'Dart: FIN special case');
  });
  test('the fall-through is GEN on both sides', () => {
    assert.match(roles, /const genDept = 'GEN';/);
    assert.match(deptFn, /: 'GEN';\s*$/m);
  });
});

describe('capability defaults (ROLE-19)', () => {
  const dart = read('lib/core/roles/capabilities.dart');
  const rows = dart.slice(dart.indexOf('enum Capability {')).split(/^  (?=\w+\()/m).slice(1).filter((s) => /CapReach\./.test(s))
    .map((s) => ({ id: /^(\w+)\(/.exec(s)[1], label: /'([^']*)'/.exec(s)[1] }));
  const json = JSON.parse(read('contracts/capabilities.json')).capabilities;
  const ids = rows.map((r) => r.id);
  const members = (s) => s.split('|').filter(Boolean);
  const ticked = (role) => json.flatMap((r, k) => (r[role].startsWith('✓') ? [rows[k].id] : []));

  const fn = (name) => { const i = rules.indexOf(`function ${name}(`); return rules.slice(i, rules.indexOf('\n    }\n', i)); };
  const bi = fn('builtin');
  const builtinCaps = (role) => {
    const i = bi.indexOf(`'${role}': {`);
    return quoted(bi.slice(bi.indexOf('[', i), bi.indexOf(']', i)));
  };
  const builtinDays = (role) => Number(new RegExp(`'${role}': \\{'termDays': (\\d+)`).exec(bi)[1]);
  const capIn = [...fn('capIn').matchAll(/'(\|[^']*\|)'/g)].map((m) => members(m[1]));
  const campusData = members(/'(\|[^']*\|)'/.exec(fn('campusData'))[1]);
  const dartDays = Object.fromEntries([...(/const defaultTermDays = \{([^}]*)\}/.exec(dart)[1]).matchAll(/'(\w+)': (\d+)/g)].map((m) => [m[1], Number(m[2])]));

  test('the JSON and the enum have the same rows and labels', () => {
    assert.equal(json.length, rows.length);
    assert.equal(rows.length, 27);
    assert.deepEqual(json.map((r) => r.label), rows.map((r) => r.label));
  });
  for (const [i, role] of ['admin', 'president', 'cr'].entries()) {
    test(`${role}: the ticked rows equal builtin(), capIn() and the helpers fixture`, () => {
      const t = ticked(role);
      same('ROLE-19', 'JSON ticks', t, 'builtin()', builtinCaps(role));
      same('ROLE-19', 'JSON ticks', t, 'capIn()', capIn[i]);
      same('ROLE-19', 'JSON ticks', t, 'helpers DEFAULT_CAPS', DEFAULT_CAPS[role]);
    });
  }
  test('term days equal Dart and 730, 365, 183', () => {
    const r = { admin: builtinDays('admin'), president: builtinDays('president'), cr: builtinDays('cr') };
    assert.deepEqual(r, dartDays, 'ROLE-19: rules builtin() termDays vs Dart defaultTermDays');
    assert.deepEqual(r, { admin: 730, president: 365, cr: 183 });
  });
  test('campusData() is the rows whose admin cell says own campus', () => {
    const own = json.map((r, k) => (r.admin.includes('own campus') ? rows[k].id : null)).filter(Boolean);
    same('ROLE-19', 'campusData()', campusData, 'JSON admin "own campus"', own);
  });
  test('customMayAny() everywhere rows and campusData() together are every row', () => {
    const body = fn('customMayAny');
    const every = quoted(body.slice(body.indexOf('hasAny([', body.indexOf("c == 'all'")) + 7, body.indexOf('])', body.indexOf("c == 'all'"))));
    same('W0', 'customMayAny everywhere rows + campusData()', uniq([...every, ...campusData, 'approveContributors']), 'enum ids', ids); // approveContributors: never an everywhere ask
    assert.deepEqual(every.filter((x) => campusData.includes(x)), []);
  });
  test('every id named is an enum id', () => {
    const named = uniq([...capIn.flat(), ...campusData, ...['admin', 'president', 'cr'].flatMap(builtinCaps), ...Object.values(DEFAULT_CAPS).flat()]);
    assert.deepEqual(named.filter((x) => !ids.includes(x)), []);
  });
});

// C5b: the `use` id list in the users rules equals Dart's useKeys (a module not in useKeys is just not synced, so a new
// module can never make a push fail).
describe('users.use ids', () => {
  test('rules list equals useKeys', () => {
    const dart = read('lib/core/usage/screen_score.dart');
    const ids = quoted(dart.slice(dart.indexOf('const useKeys'), dart.indexOf('};', dart.indexOf('const useKeys'))));
    const m = rules.match(/function useOk[\s\S]*?hasOnly\(\[([^\]]*)\]/);
    assert.ok(m && ids.length, 'use id list or tierOf not found');
    same('use ids', 'rules', quoted(m[1]).filter((k) => k !== 'at'), 'useKeys', ids);
  });
});
