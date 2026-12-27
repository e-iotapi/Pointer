// Lane 3: anonymous telemetry, learned course tags and cold-start defaults in D1, plus the owner's summary.
// Nothing here stores or forwards an email, uid, name, mark or grade: callers are keyed by HMAC(uid:day).
import type { Env } from "./firestore";
import { CAMPUSES } from "./hub";
import { canReadCampus, verifyBearer, type VerifiedCaller } from "./auth";
import { getHubStub } from "./shared_cache";

const MAX_BODY = 16_384;
const MAX_EVENTS = 30;
const MAX_TAGS = 60;
const MAX_PROPS_BYTES = 512;
const DAY_MS = 86_400_000;
const IST_OFFSET_MS = 330 * 60_000;
const KEEP_EVENTS_DAYS = 90;
const PRUNE_EVERY_MS = 6 * 3_600_000;
export const LEARN_TAGS_TTL_MS = 6 * 3_600_000;
export const LEARN_DEFAULTS_TTL_MS = 24 * 3_600_000;

export const ALLOWED_EVENTS = new Set(["screen_view", "action", "funnel", "error", "perf"]);
export const ALLOWED_TAGS = new Set(["CORE", "DEL", "HUEL", "OPEL"]);
const NAME = /^[a-z0-9._:/-]{1,64}$/;
const PROP_KEY = /^[a-zA-Z0-9_.-]{1,40}$/;
const PII_KEY = /email|uid|name|grade|mark|score|token|auth|secret|pass/i;
const COURSE = /^[A-Z0-9][A-Z0-9 _-]{1,23}$/;
const META: Record<string, RegExp> = {
  batch: /^[0-9]{4}$/,
  prog: /^[A-Za-z0-9]{1,8}$/,
  app_channel: /^(stable|beta|staging)$/,
  platform: /^(ios|android|desktop|pwa|web)$/,
};

const ttlMemo = new Map<string, { body: string; at: number }>();
let lastPruneAt = 0;

export function resetTelemetryCaches(): void {
  ttlMemo.clear();
  lastPruneAt = 0;
}

const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { "Content-Type": "application/json" } });
const bytes = (s: string) => new TextEncoder().encode(s).byteLength;
const isPlain = (x: unknown): x is Record<string, unknown> => typeof x === "object" && x !== null && !Array.isArray(x);

export async function hmacHex(secret: string, message: string): Promise<string> {
  const enc = new TextEncoder();
  const key = await crypto.subtle.importKey("raw", enc.encode(secret), { name: "HMAC", hash: "SHA-256" }, false, ["sign"]);
  const sig = new Uint8Array(await crypto.subtle.sign("HMAC", key, enc.encode(message)));
  return Array.from(sig, (b) => b.toString(16).padStart(2, "0")).join("");
}

/** `YYYY-MM-DD` in India (UTC+05:30). */
export const istDay = (tsMs: number): string => new Date(tsMs + IST_OFFSET_MS).toISOString().slice(0, 10);

export function scrubProps(raw: unknown): Record<string, string | number | boolean | null> {
  const out: Record<string, string | number | boolean | null> = {};
  if (!isPlain(raw)) return out;
  for (const [k, v] of Object.entries(raw)) {
    if (PII_KEY.test(k) || !PROP_KEY.test(k)) continue;
    let val: string | number | boolean | null;
    if (typeof v === "string") {
      if (v.length > 120 || v.includes("@")) continue;
      val = v;
    } else if ((typeof v === "number" && Number.isFinite(v)) || typeof v === "boolean" || v === null) val = v;
    else continue;
    out[k] = val;
    if (bytes(JSON.stringify(out)) > MAX_PROPS_BYTES) {
      delete out[k];
      break; // drop this key and every later one
    }
  }
  return out;
}

function requireDb(env: Env): D1Database | Response {
  return env.DB ?? json({ error: "telemetry unavailable" }, 503);
}

function requireHmacSecret(env: Env): string | Response {
  return env.ANON_HMAC_SECRET || json({ error: "telemetry unavailable" }, 503);
}

/** The JSON body, refused past MAX_BODY bytes whatever Content-Length claims. */
async function readJson(req: Request): Promise<{ body: unknown } | Response> {
  if (Number(req.headers.get("Content-Length") ?? 0) > MAX_BODY) return json({ error: "too large" }, 413);
  const reader = req.body?.getReader();
  const chunks: Uint8Array[] = [];
  let n = 0;
  for (;;) {
    const r = reader ? await reader.read() : { done: true as const, value: undefined };
    if (r.done) break;
    n += r.value.byteLength;
    if (n > MAX_BODY) {
      await reader!.cancel();
      return json({ error: "too large" }, 413);
    }
    chunks.push(r.value);
  }
  const buf = new Uint8Array(n);
  let o = 0;
  for (const c of chunks) buf.set(c, (o += c.byteLength) - c.byteLength);
  try {
    return { body: JSON.parse(new TextDecoder().decode(buf)) };
  } catch {
    return json({ error: "bad json" }, 400);
  }
}

/** Auth, D1 and the HMAC secret: the three gates every write route shares. */
async function gate(req: Request, env: Env): Promise<{ caller: VerifiedCaller; db: D1Database; secret: string } | Response> {
  const caller = await verifyBearer(req, env);
  if (caller instanceof Response) return caller;
  const db = requireDb(env);
  if (db instanceof Response) return db;
  const secret = requireHmacSecret(env);
  if (secret instanceof Response) return secret;
  return { caller, db, secret };
}

// POST /t
export async function handleTelemetryPost(req: Request, env: Env, ctx: ExecutionContext): Promise<Response> {
  const g = await gate(req, env);
  if (g instanceof Response) return g;
  const { caller, db, secret } = g;
  const read = await readJson(req);
  if (read instanceof Response) return read;
  const body = read.body;
  if (!isPlain(body)) return json({ error: "bad body" }, 400);
  const events = body.events;
  if (!Array.isArray(events) || !events.length || events.length > MAX_EVENTS) return json({ error: "bad events" }, 400);

  let campus = caller.campus;
  if (caller.isOwner && body.campus !== undefined) {
    if (typeof body.campus !== "string" || !CAMPUSES.includes(body.campus)) return json({ error: "bad campus" }, 400);
    campus = body.campus;
  }
  campus ??= caller.isOwner ? "goa" : null;
  if (!campus) return json({ error: "bad campus" }, 400);

  const accepted: { event: string; name: string; props: Record<string, string | number | boolean | null> }[] = [];
  for (const e of events) {
    if (!isPlain(e) || typeof e.event !== "string" || !ALLOWED_EVENTS.has(e.event) || typeof e.name !== "string" || !NAME.test(e.name)) {
      return json({ error: "bad event" }, 400);
    }
    accepted.push({ event: e.event, name: e.name, props: scrubProps(e.props) });
  }
  const meta = (k: string) => (typeof body[k] === "string" && META[k].test(body[k] as string) ? (body[k] as string) : null);
  const batch = meta("batch"), prog = meta("prog"), appChannel = meta("app_channel"), platform = meta("platform");

  const now = Date.now();
  const day = istDay(now);
  const anonId = await hmacHex(secret, `${caller.uid}:${day}`);
  const ins = db.prepare(
    "INSERT INTO telemetry_events (ts, day, anon_id, campus, batch, prog, app_channel, platform, event, name, props) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)"
  );
  const up = db.prepare(
    "INSERT INTO telemetry_daily (day, campus, event, name, count) VALUES (?, ?, ?, ?, 1) ON CONFLICT(day, campus, event, name) DO UPDATE SET count = count + 1"
  );
  try {
    await db.batch(
      accepted.flatMap((e) => [
        ins.bind(now, day, anonId, campus, batch, prog, appChannel, platform, e.event, e.name, Object.keys(e.props).length ? JSON.stringify(e.props) : null),
        up.bind(day, campus, e.event, e.name),
      ])
    );
  } catch {
    return json({ error: "telemetry unavailable" }, 503);
  }

  if (now - lastPruneAt >= PRUNE_EVERY_MS) {
    lastPruneAt = now;
    ctx.waitUntil(
      db.prepare("DELETE FROM telemetry_events WHERE day < ?").bind(istDay(now - KEEP_EVENTS_DAYS * DAY_MS)).run().then(() => {}, () => {})
    );
  }

  if (env.POSTHOG_API_KEY && env.POSTHOG_HOST) {
    const payload = {
      api_key: env.POSTHOG_API_KEY,
      batch: accepted.map((e) => ({
        event: `${e.event}:${e.name}`,
        distinct_id: anonId,
        timestamp: new Date(now).toISOString(),
        properties: {
          ...e.props,
          campus,
          ...(batch ? { batch } : {}),
          ...(prog ? { prog } : {}),
          ...(appChannel ? { app_channel: appChannel } : {}),
          ...(platform ? { platform } : {}),
          env: env.PROJECT_ID === "pointer-staging" ? "staging" : "prod",
          $process_person_profile: false,
        },
      })),
    };
    const url = `${env.POSTHOG_HOST.replace(/\/$/, "")}/batch/`;
    ctx.waitUntil(
      (async () => {
        try {
          await fetch(url, { method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify(payload) });
        } catch {}
      })()
    );
  }

  return json({ accepted: accepted.length }, 202);
}

// POST /learn/tags
export async function handleLearnTagsPost(req: Request, env: Env): Promise<Response> {
  const g = await gate(req, env);
  if (g instanceof Response) return g;
  const { caller, db, secret } = g;
  const read = await readJson(req);
  if (read instanceof Response) return read;
  const body = read.body;
  if (!isPlain(body)) return json({ error: "bad body" }, 400);
  const campus = body.campus ?? caller.campus;
  if (typeof campus !== "string" || !CAMPUSES.includes(campus)) return json({ error: "bad campus" }, 400);
  if (!canReadCampus(caller, campus)) return json({ error: "forbidden" }, 403);
  const tags = body.tags;
  if (!Array.isArray(tags) || !tags.length || tags.length > MAX_TAGS) return json({ error: "bad tags" }, 400);

  const items: { courseId: string; tag: string }[] = [];
  for (const t of tags) {
    const courseId = isPlain(t) && typeof t.course_id === "string" ? t.course_id.trim().toUpperCase() : "";
    if (!COURSE.test(courseId) || !isPlain(t) || typeof t.tag !== "string" || !ALLOWED_TAGS.has(t.tag)) {
      return json({ error: "bad tag" }, 400);
    }
    items.push({ courseId, tag: t.tag });
  }
  const now = Date.now();
  const up = db.prepare(
    "INSERT INTO learned_course_tags (voter_hash, campus, course_id, tag, updated_at) VALUES (?, ?, ?, ?, ?) ON CONFLICT(voter_hash) DO UPDATE SET tag = excluded.tag, updated_at = excluded.updated_at"
  );
  const stmts = await Promise.all(
    items.map(async (i) => up.bind(await hmacHex(secret, `${caller.uid}:${campus}:${i.courseId}`), campus, i.courseId, i.tag, now))
  );
  try {
    await db.batch(stmts);
  } catch {
    return json({ error: "telemetry unavailable" }, 503);
  }
  return json({ updated: stmts.length });
}

/** A campus read gate for the GET routes: campus, auth, reach, D1. */
async function readGate(req: Request, env: Env, campus: string): Promise<D1Database | Response> {
  if (!CAMPUSES.includes(campus)) return new Response("not found", { status: 404 });
  const caller = await verifyBearer(req, env);
  if (caller instanceof Response) return caller;
  if (!canReadCampus(caller, campus)) return new Response("forbidden", { status: 403 });
  return requireDb(env);
}

/** `compute()`'s body, kept `ttl` in the isolate and in the campus hub's SQLite. */
async function ttlCached(env: Env, campus: string, key: string, ttl: number, compute: () => Promise<string>): Promise<Response> {
  const now = Date.now();
  const memo = ttlMemo.get(key);
  if (memo && now - memo.at < ttl) return reply(memo.body);
  const hub = getHubStub(env, campus);
  const stored = await hub.getCached(key).catch(() => null);
  if (stored && now - stored.updatedAt < ttl) {
    ttlMemo.set(key, { body: stored.body, at: stored.updatedAt });
    return reply(stored.body);
  }
  let body: string;
  try {
    body = await compute();
  } catch {
    return json({ error: "telemetry unavailable" }, 503);
  }
  ttlMemo.set(key, { body, at: now });
  await hub.putCached(key, "ttl", body).catch(() => {});
  return reply(body);
}
const reply = (body: string) => new Response(body, { headers: { "Content-Type": "application/json", "Cache-Control": "private, max-age=0" } });

// GET /learn/tags/<campus>
export async function handleLearnTagsGet(req: Request, env: Env, campus: string): Promise<Response> {
  const db = await readGate(req, env, campus);
  if (db instanceof Response) return db;
  return ttlCached(env, campus, `learn_tags:${campus}`, LEARN_TAGS_TTL_MS, async () => {
    const { results } = await db
      .prepare("SELECT course_id, tag, COUNT(*) AS n FROM learned_course_tags WHERE campus = ? GROUP BY course_id, tag")
      .bind(campus)
      .all<{ course_id: string; tag: string; n: number }>();
    const courses: Record<string, Record<string, number>> = {};
    for (const r of results) {
      if (!ALLOWED_TAGS.has(r.tag)) continue;
      const c = (courses[r.course_id] ??= { CORE: 0, DEL: 0, HUEL: 0, OPEL: 0, total: 0 });
      c[r.tag] += Number(r.n);
      c.total += Number(r.n);
    }
    return JSON.stringify({ campus, updatedAt: Date.now(), courses });
  });
}

// GET /learn/defaults/<campus>
export async function handleLearnDefaultsGet(req: Request, env: Env, campus: string): Promise<Response> {
  const db = await readGate(req, env, campus);
  if (db instanceof Response) return db;
  return ttlCached(env, campus, `learn_defaults:${campus}`, LEARN_DEFAULTS_TTL_MS, async () => {
    const now = Date.now();
    const row = await db
      .prepare("SELECT payload, updated_at FROM cold_start_defaults WHERE campus = ?")
      .bind(campus)
      .first<{ payload: string; updated_at: number }>();
    if (row && now - Number(row.updated_at) < LEARN_DEFAULTS_TTL_MS) return row.payload;
    const since = istDay(now - 30 * DAY_MS);
    const top = async (event: string) =>
      (
        await db
          .prepare(
            "SELECT name, SUM(count) AS n FROM telemetry_daily WHERE campus = ? AND event = ? AND day >= ? GROUP BY name ORDER BY n DESC, name LIMIT 10"
          )
          .bind(campus, event, since)
          .all<{ name: string; n: number }>()
      ).results.map((r) => r.name);
    const payload = JSON.stringify({ campus, updatedAt: now, screens: await top("screen_view"), actions: await top("action") });
    await db
      .prepare(
        "INSERT INTO cold_start_defaults (campus, payload, updated_at) VALUES (?, ?, ?) ON CONFLICT(campus) DO UPDATE SET payload = excluded.payload, updated_at = excluded.updated_at"
      )
      .bind(campus, payload, now)
      .run();
    return payload;
  });
}

// GET /analytics/summary (owners only)
export async function handleAnalyticsSummary(req: Request, env: Env): Promise<Response> {
  const caller = await verifyBearer(req, env);
  if (caller instanceof Response) return caller;
  if (!caller.isOwner) return new Response("forbidden", { status: 403 });
  const db = requireDb(env);
  if (db instanceof Response) return db;
  const url = new URL(req.url);
  const asked = Math.trunc(Number(url.searchParams.get("days") ?? 30));
  const days = Number.isFinite(asked) ? Math.min(90, Math.max(1, asked)) : 30;
  const campus = url.searchParams.get("campus");
  if (campus !== null && !CAMPUSES.includes(campus)) return json({ error: "bad campus" }, 400);
  const since = istDay(Date.now() - (days - 1) * DAY_MS);
  let results: { day: string; event: string; name: string; n: number }[];
  try {
    ({ results } = await db
    .prepare(
      `SELECT day, event, name, SUM(count) AS n FROM telemetry_daily WHERE day >= ?${campus ? " AND campus = ?" : ""} GROUP BY day, event, name`
    )
    .bind(...(campus ? [since, campus] : [since]))
    .all<{ day: string; event: string; name: string; n: number }>());
  } catch {
    return json({ error: "telemetry unavailable" }, 503);
  }

  const totalsByEvent: Record<string, number> = {};
  const byName: Record<string, Record<string, number>> = {};
  const daily: Record<string, { day: string; total: number; byEvent: Record<string, number> }> = {};
  for (const r of results) {
    const n = Number(r.n);
    totalsByEvent[r.event] = (totalsByEvent[r.event] ?? 0) + n;
    const names = (byName[r.event] ??= {});
    names[r.name] = (names[r.name] ?? 0) + n;
    const d = (daily[r.day] ??= { day: r.day, total: 0, byEvent: {} });
    d.total += n;
    d.byEvent[r.event] = (d.byEvent[r.event] ?? 0) + n;
  }
  const ranked = (event: string, limit = 20) =>
    Object.entries(byName[event] ?? {})
      .map(([name, count]) => ({ name, count }))
      .sort((a, b) => b.count - a.count || (a.name < b.name ? -1 : 1))
      .slice(0, limit);
  return json({
    days,
    campus: campus ?? "all",
    totalsByEvent,
    topScreens: ranked("screen_view"),
    topActions: ranked("action"),
    funnels: ranked("funnel", 50),
    errors: ranked("error", 50),
    dailySeries: Object.values(daily).sort((a, b) => (a.day < b.day ? -1 : 1)),
  });
}
