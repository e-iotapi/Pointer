#!/usr/bin/env node
// Layer 4: replays the writes the Dart journeys recorded (test/journeys/recording_firestore.dart,
// build/qa/recorded_writes.jsonl) against the real firestore.rules on the Firestore emulator, each
// under its actor's signed-in context. A denied write is a RULES_MISMATCH: the app does something
// the rules refuse. Exit 1 on any mismatch, 2 when a write failed for another reason (missing seed
// state, bad record).
// Usage (repo root): node tools/flows/replay_rules.mjs [--in <jsonl>] [--dry-run]
//   Uses a Firestore emulator already on 127.0.0.1:8085, else re-runs itself inside
//   `firebase emulators:exec --only firestore --project demo-pointer`.
import { readFileSync, existsSync } from 'node:fs';
import { createRequire } from 'node:module';
import { connect } from 'node:net';
import { spawnSync } from 'node:child_process';
import { join, dirname, resolve } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';

export const ROOT = resolve(dirname(fileURLToPath(import.meta.url)), '../..');
export const DEFAULT_IN = 'build/qa/recorded_writes.jsonl';
export const ACCOUNTS = 'test_env/accounts.json';
const HOST = '127.0.0.1';
const PORT = Number(process.env.RULES_PORT ?? 8085);
const OPS = new Set(['set', 'update', 'delete']);

// Actors of test/helpers/fake_seed.dart (made-up people) -> the test_env/accounts.json key whose
// roles they hold. Names only: the addresses stay in the recording and in accounts.json.
export const SEED_ROLES = {
  'Owner One': 'owner',
  'Kavya Nair': 'admin',
  'Meera Iyer': 'president',
  'Rohan Deshpande': 'president',
  'Arjun Rao': 'cr',
  'Ishita Menon': 'cr',
  'Priya Sharma': 'student_full',
};

/// One record per non-empty line; throws on the first malformed line, naming it.
export function parseJsonl(text) {
  const out = [];
  text.split('\n').forEach((line, i) => {
    if (!line.trim()) return;
    let r;
    try {
      r = JSON.parse(line);
    } catch (e) {
      throw new Error(`line ${i + 1}: malformed JSON (${e.message})`);
    }
    const bad = recordProblem(r);
    if (bad) throw new Error(`line ${i + 1}: ${bad}`);
    out.push({ ...r, line: i + 1 });
  });
  return out;
}

const docPath = (p) => typeof p === 'string' && p.split('/').length % 2 === 0 && !p.split('/').includes('');

function recordProblem(r) {
  if (!r || typeof r !== 'object' || Array.isArray(r)) return 'not an object';
  if (typeof r.flow !== 'string') return 'no flow';
  const writes = r.op === 'batch' ? r.writes : [r];
  if (!Array.isArray(writes) || !writes.length) return 'batch has no writes';
  for (const w of writes) {
    if (!OPS.has(w?.op)) return `unknown op ${JSON.stringify(w?.op)}`;
    if (!docPath(w.path)) return `not a document path: ${JSON.stringify(w.path)}`;
    if (w.op !== 'delete' && (!w.data || typeof w.data !== 'object')) return `${w.op} ${w.path} has no data`;
  }
  return null;
}

/// The writes of a record: a batch's members, else the record itself.
export const writesOf = (r) => (r.op === 'batch' ? r.writes : [r]);

const only = (v, k) => Object.keys(v).length === 1 && k in v;

/// A recorded value back as a Firestore value. fv: { Timestamp, FieldValue: { serverTimestamp,
/// increment, deleteField, arrayUnion, arrayRemove }, GeoPoint, docRef(path) }.
export function decodeValue(val, fv) {
  if (val === null || typeof val !== 'object') return val;
  if (Array.isArray(val)) return val.map((x) => decodeValue(x, fv));
  const F = fv.FieldValue;
  if (only(val, '$ts')) return fv.Timestamp.fromMillis(val.$ts);
  if (only(val, '$inc')) return F.increment(val.$inc);
  if (only(val, '$del')) return F.deleteField();
  if (only(val, '$ref')) return fv.docRef(val.$ref);
  if (only(val, '$geo')) return new fv.GeoPoint(val.$geo[0], val.$geo[1]);
  if (only(val, '$op') && val.$op === 'serverTimestamp') return F.serverTimestamp();
  if ('$op' in val && 'items' in val && Object.keys(val).length === 2) {
    const items = decodeValue(val.items, fv);
    if (val.$op === 'arrayUnion') return F.arrayUnion(...items);
    if (val.$op === 'arrayRemove') return F.arrayRemove(...items);
  }
  if ('$repr' in val) throw new Error(`cannot replay an unknown value ${JSON.stringify(val.$repr)}`);
  if ('$op' in val) throw new Error(`unknown FieldValue ${JSON.stringify(val.$op)}`);
  return Object.fromEntries(Object.entries(val).map(([k, v]) => [k, decodeValue(v, fv)]));
}

/// A recorded field path ("a.b", or a FieldPath whose components were joined with ".") as
/// components. An e-mail address is one component: FieldPath(['p', email]) records as "p.<email>".
// shortcut: an email-looking tail is kept whole (a dotted local part splits); record FieldPath keys distinctly if a key ever
// has a dot outside an address.
export function fieldPathOf(key) {
  const parts = key.split('.');
  const at = parts.findIndex((p) => p.includes('@'));
  if (at < 0) return parts;
  // The address starts at the component holding '@' and runs to the end (its domain has dots).
  return [...parts.slice(0, at), parts.slice(at).join('.')];
}

/// The auth context a record replays under. The recorded address is kept (the data carries it,
/// and the rules compare the two); the roles come from test_env/accounts.json: the account with
/// that exact address, else the account whose key the fake_seed actor maps to (SEED_ROLES, then
/// the role an audit entry in the record names).
export function mapActorEmail(record, accountsConfig) {
  const accounts = accountsConfig?.accounts ?? [];
  const email = (record.actorEmail ?? '').toLowerCase();
  const exact = email && accounts.find((a) => a.email?.toLowerCase() === email);
  let key = exact?.key, via = exact ? 'exact' : null;
  if (!exact) {
    key = SEED_ROLES[record.actor] ?? auditRole(record);
    if (key) via = 'role';
  }
  const acc = key ? accounts.find((a) => a.key === key) : null;
  const uid = uidFor(record.actor ?? '');
  if (!acc) return { email: email || null, uid, name: record.actor ?? null, key: null, owner: false, roles: [], via: 'none' };
  return {
    email: email || acc.email.toLowerCase(),
    uid,
    name: record.actor || acc.name || key,
    key,
    owner: acc.owner === true,
    roles: acc.roles ?? [],
    via,
  };
}

/// The uid a journey signs in with (test/journeys/harness.dart sets myUid the same way); the rules
/// key a review by sha256(uid + course), so the replay must use it.
export const uidFor = (name) => `u-${name.toLowerCase().replaceAll(' ', '-')}`;

const AUDIT_ROLE = { owner: 'owner', admin: 'admin', president: 'president', dept: 'president', cr: 'cr', course: 'cr' };
function auditRole(record) {
  for (const w of writesOf(record)) {
    const role = w.path?.startsWith('audit/') ? w.data?.actor?.role : null;
    if (AUDIT_ROLE[role]) return AUDIT_ROLE[role];
  }
  return null;
}

/// One line saying which write the rules refused and what to do.
export function formatMismatch({ flow, actor, op, path, error }) {
  const msg = String(error?.message ?? error ?? 'denied');
  const why = msg.split('\n')[0].trim();
  // The emulator lists every rule it tried; the `false for` ones are where the write was refused.
  const at = [...new Set([...msg.matchAll(/false for '(\w+)' @ L(\d+)/g)].map((m) => `L${m[2]} (${m[1]})`))];
  const where = Array.isArray(path) ? path.join(', ') : path;
  return `RULES_MISMATCH: flow=${flow} actor=${actor} op=${op} path=${where} :: ${why}` +
    (at.length ? ` denied at firestore.rules ${at.join(', ')} ` : ' ') +
    '(the journey made this write but firestore.rules denies it: fix the rule or the app write)';
}

/// Stand-ins for the Firestore SDK so --dry-run decodes every value without one.
export const DRY_FV = {
  Timestamp: { fromMillis: (ms) => ({ ts: ms }) },
  FieldValue: {
    serverTimestamp: () => ({ fv: 'serverTimestamp' }),
    increment: (n) => ({ fv: 'increment', n }),
    deleteField: () => ({ fv: 'delete' }),
    arrayUnion: (...items) => ({ fv: 'arrayUnion', items }),
    arrayRemove: (...items) => ({ fv: 'arrayRemove', items }),
  },
  GeoPoint: class { constructor(lat, lng) { Object.assign(this, { lat, lng }); } },
  docRef: (p) => ({ ref: p }),
};

/// `role|scope` -> expiry (ms) of the actor's grants as the recording shows them (a directory
/// entry's roles[].until must equal the grant's expiresAt, so the seeded grant uses it).
export function grantExpiries(records, email) {
  const out = {};
  for (const r of records) {
    if ((r.actorEmail ?? '').toLowerCase() !== email) continue;
    for (const w of writesOf(r)) {
      for (const g of Array.isArray(w.data?.roles) ? w.data.roles : []) {
        if (g?.role && g?.scope && typeof g.until?.$ts === 'number') out[`${g.role}|${g.scope}`] = g.until.$ts;
      }
    }
  }
  return out;
}

/// Professors the recorded data names (a review's professorId, an offering's professors), with
/// the campus they are named on: the rules check such a professor exists on that campus.
export function referencedProfessors(records) {
  const out = {};
  const walk = (v, campus) => {
    if (!v || typeof v !== 'object') return;
    if (Array.isArray(v)) return v.forEach((x) => walk(x, campus));
    const here = typeof v.campus === 'string' ? v.campus : campus;
    if (typeof v.professorId === 'string') out[v.professorId] ??= here;
    if (Array.isArray(v.professors)) for (const p of v.professors) if (typeof p === 'string') out[p] ??= here;
    for (const x of Object.values(v)) walk(x, here);
  };
  for (const r of records) for (const w of writesOf(r)) walk(w.data, null);
  return Object.fromEntries(Object.entries(out).map(([id, c]) => [id, c ?? 'goa']));
}

/// Parses, decodes and maps every record; the summary --dry-run prints. Throws on a bad record.
export function dryRun(text, accountsConfig) {
  const records = parseJsonl(text);
  let writes = 0;
  const actors = {};
  for (const r of records) {
    for (const w of writesOf(r)) {
      writes++;
      try {
        if (w.data) decodeValue(w.data, DRY_FV);
        if (w.op === 'update') Object.keys(w.data).forEach(fieldPathOf);
      } catch (e) {
        throw new Error(`line ${r.line} ${w.op} ${w.path}: ${e.message}`);
      }
    }
    const a = mapActorEmail(r, accountsConfig);
    actors[`${r.actor} -> ${a.key ?? 'no account'} (${a.via})`] = true;
  }
  return { records: records.length, writes, actors: Object.keys(actors) };
}

// ---- Emulator run -----------------------------------------------------------

const portOpen = () => new Promise((ok) => {
  const s = connect(PORT, HOST);
  s.once('connect', () => { s.destroy(); ok(true); });
  s.once('error', () => ok(false));
});

/// The rules-test packages, from test/rules/node_modules (one CommonJS copy of firebase for both).
function sdk() {
  const req = createRequire(join(ROOT, 'test/rules/package.json'));
  try {
    return { rut: req('@firebase/rules-unit-testing'), fs: req('firebase/firestore') };
  } catch (e) {
    throw new Error(`run \`npm install\` in test/rules first (${e.message.split('\n')[0]})`);
  }
}

const days = (Timestamp, n) => Timestamp.fromMillis(Date.now() + n * 864e5);
const campusOf = (email) => email.split('@')[1]?.split('.')[0] ?? 'goa';

/// The baseline every flow starts from: the actors' people docs, owner doc and grants (the shape
/// test/rules/helpers.mjs seeds), plus the shared docs the recorded flows update in place.
async function seedBaseline(env, fs, actors, professors) {
  const { doc, setDoc, Timestamp } = fs;
  await env.withSecurityRulesDisabled(async (c) => {
    const db = c.firestore();
    await setDoc(doc(db, 'config', 'grantTerms'), { crDays: 183, presidentDays: 365, adminDays: 730 });
    for (const a of actors) {
      if (!a.email) continue;
      await setDoc(doc(db, 'people', a.email), { name: a.name, campus: campusOf(a.email), firstSignIn: 1 });
      if (a.owner) await setDoc(doc(db, 'owners', a.email), { email: a.email, name: a.name, active: true });
      const presidentOf = [], courses = [];
      let admin = false;
      for (const g of a.roles) {
        const until = a.expiries?.[`${g.role}|${g.scope}`];
        const expiresAt = until ? Timestamp.fromMillis(until) : days(Timestamp, g.expiresInDays ?? 100);
        const { expiresInDays, ...grant } = g;
        await setDoc(doc(db, 'grants', `${g.role}|${g.campus}|${g.scope}|${a.email}`), {
          ...grant, email: a.email, name: a.name, active: true, expiresAt,
        });
        if (g.role === 'admin') admin = true;
        if (g.role === 'dept') presidentOf.push(g.scope);
        if (g.role === 'course') courses.push(g.scope);
      }
      if (a.roles.length) {
        await setDoc(doc(db, 'staff', a.email), {
          email: a.email, name: a.name, campus: a.roles[0].campus, admin, presidentOf, courses, owner: false,
          expiresAt: days(Timestamp, 100),
        });
      }
    }
    for (const campus of ['goa', 'hyderabad', 'pilani']) await setDoc(doc(db, 'repIndex', campus), { p: {} });
    for (const [id, campus] of Object.entries(professors)) {
      await setDoc(doc(db, 'professors', id), { name: `Professor ${id}`, campus });
    }
  });
}

function toSdkWrite(fs, db, w) {
  const fv = {
    Timestamp: fs.Timestamp,
    GeoPoint: fs.GeoPoint,
    docRef: (p) => fs.doc(db, p),
    FieldValue: {
      serverTimestamp: fs.serverTimestamp, increment: fs.increment, deleteField: fs.deleteField,
      arrayUnion: fs.arrayUnion, arrayRemove: fs.arrayRemove,
    },
  };
  const ref = fs.doc(db, w.path);
  if (w.op === 'delete') return (b) => b.delete(ref);
  if (w.op === 'update') {
    const pairs = Object.entries(w.data).flatMap(([k, v]) => [new fs.FieldPath(...fieldPathOf(k)), decodeValue(v, fv)]);
    return (b) => b.update(ref, ...pairs);
  }
  const data = decodeValue(w.data, fv);
  const opts = w.mergeFields ? { mergeFields: w.mergeFields.map((k) => new fs.FieldPath(...fieldPathOf(k))) }
    : w.merge ? { merge: true } : undefined;
  return (b) => (opts ? b.set(ref, data, opts) : b.set(ref, data));
}

async function replay(records, accountsConfig) {
  const { rut, fs } = sdk();
  const env = await rut.initializeTestEnvironment({
    // Its own emulator project, so up.sh's demo-pointer seed is never touched.
    projectId: process.env.RULES_PROJECT ?? 'demo-replay-rules',
    firestore: { rules: readFileSync(join(ROOT, 'firestore.rules'), 'utf8'), host: HOST, port: PORT },
  });
  const actors = new Map();
  for (const r of records) {
    const a = mapActorEmail(r, accountsConfig);
    if (a.email) actors.set(a.email, { ...a, expiries: grantExpiries(records, a.email) });
  }
  const professors = referencedProfessors(records);
  const mismatches = [], broken = [];
  let ok = 0, flow = null;
  try {
    for (const r of records) {
      // Each flow (one journey run) starts from the baseline; a flow's own writes build on each other.
      if (r.flow !== flow) {
        await env.clearFirestore();
        await seedBaseline(env, fs, [...actors.values()], professors);
        flow = r.flow;
      }
      const a = mapActorEmail(r, accountsConfig);
      const db = a.email
        ? env.authenticatedContext(a.uid, { email: a.email, email_verified: true, name: a.name }).firestore()
        : env.unauthenticatedContext().firestore();
      const ws = writesOf(r);
      const paths = ws.map((w) => w.path);
      try {
        const b = fs.writeBatch(db);
        for (const w of ws) toSdkWrite(fs, db, w)(b);
        await b.commit();
        ok++;
        console.log(`ok   line ${r.line} ${r.flow} ${r.op} as ${r.actor} (${a.key ?? 'no account'}, ${a.via}): ${paths.join(', ')}`);
      } catch (e) {
        const code = e?.code ?? '';
        const entry = { flow: r.flow, actor: `${r.actor} (${a.key ?? 'no account'})`, op: r.op, path: paths, error: e };
        if (/permission-denied|PERMISSION_DENIED/i.test(`${code} ${e?.message}`)) {
          mismatches.push(entry);
          console.error(`line ${r.line}: ${formatMismatch(entry)}`);
        } else {
          broken.push(entry);
          const hint = /not-found|NOT_FOUND/i.test(`${code} ${e?.message}`)
            ? 'SEED_MISSING: a document this write needs is not in the baseline (seedBaseline in tools/flows/replay_rules.mjs)'
            : 'REPLAY_ERROR';
          console.error(`line ${r.line}: ${hint}: flow=${r.flow} op=${r.op} path=${paths.join(', ')} :: ${String(e?.message ?? e).split('\n')[0]}`);
        }
      }
    }
  } finally {
    await env.cleanup();
  }
  console.log(`replay_rules: ${ok} ok, ${mismatches.length} RULES_MISMATCH, ${broken.length} other failures, of ${records.length} recorded writes`);
  return mismatches.length ? 1 : broken.length ? 2 : 0;
}

async function main(argv) {
  const at = argv.indexOf('--in');
  const input = resolve(ROOT, at >= 0 ? argv[at + 1] ?? '' : DEFAULT_IN);
  if (!existsSync(input)) {
    console.error(`replay_rules: ${input} not found (run the journeys with RECORD_WRITES=1 first)`);
    return 2;
  }
  const text = readFileSync(input, 'utf8');
  const accounts = JSON.parse(readFileSync(join(ROOT, ACCOUNTS), 'utf8'));
  if (argv.includes('--dry-run')) {
    const s = dryRun(text, accounts);
    console.log(`replay_rules --dry-run: ${s.records} records, ${s.writes} writes decode cleanly`);
    for (const a of s.actors) console.log(`  actor ${a}`);
    return 0;
  }
  const records = parseJsonl(text);
  if (!records.length) {
    console.log('replay_rules: no recorded writes');
    return 0;
  }
  if (await portOpen()) return replay(records, accounts);
  if (process.env.REPLAY_IN_EMULATOR) {
    console.error(`replay_rules: no Firestore emulator on ${HOST}:${PORT}`);
    return 2;
  }
  // The emulator binds 8085: take tools/qa/heavy.sh's emu lane for it.
  const cmd = ['node', 'tools/flows/replay_rules.mjs', ...argv].map((a) => `'${a.replace(/'/g, "'\\''")}'`).join(' ');
  const r = spawnSync('tools/qa/heavy.sh', ['firebase', 'emulators:exec', '--only', 'firestore', '--project', 'demo-pointer', cmd], {
    cwd: ROOT, stdio: 'inherit', env: { ...process.env, REPLAY_IN_EMULATOR: '1' },
  });
  return r.status ?? 2;
}

if (import.meta.url === pathToFileURL(process.argv[1] ?? '').href) {
  main(process.argv.slice(2)).then((c) => process.exit(c), (e) => {
    console.error(`replay_rules: ${e.message}`);
    process.exit(2);
  });
}
