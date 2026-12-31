// pointer-logs: errors from students' devices, grouped, for the owner to read (server/wrangler.logs.toml).
// It holds no person: no uid, email, campus, role or address is accepted or stored, and nothing here may log a request.
import { isPlain, json, readJson } from "../http";
import { messageShape, stackFrames } from "./shape";

export interface LogEnv {
  LOG_DB: D1Database;
  ALLOWED_ORIGINS: string;
  /** Unset: the owner's routes answer 503. */
  LOG_READ_KEY?: string;
  INGEST_LIMIT?: RateLimit;
}

const MAX_BODY = 8192;
const PER_MINUTE = 10; // as INGEST_LIMIT in wrangler.logs.toml
const KEEP_MS = 30 * 86_400_000;
const PRUNE_BATCH = 1000;
const PRUNE_ROUNDS = 20; // a free Worker may run 50 queries a call

const CODES = ["flutter_error", "async_error"];
const CHANNELS = ["staging", "beta", "stable", "local"];
const STATUSES = ["open", "resolved", "ignored"];
const LOCAL = /^http:\/\/(localhost|127\.0\.0\.1)(:\d{1,5})?$/;

type Check = (v: unknown) => boolean;
const oneOf = (all: string[]): Check => (v) => all.includes(v as string);
const like = (re: RegExp): Check => (v) => typeof v === "string" && re.test(v);
const text: Check = (v) => typeof v === "string";
const REQUIRED: Record<string, Check> = { code: oneOf(CODES), message: text, channel: oneOf(CHANNELS), build: like(/^[\w.-]{1,64}$/) };
const FIELDS: Record<string, Check> = { ...REQUIRED, stack: text, route: like(/^[a-z0-9._/-]{1,128}$/) };
const FILTERS: Record<string, Check> = { status: oneOf(STATUSES), channel: REQUIRED.channel, build: REQUIRED.build };

type Entry = { code: string; message: string; channel: string; build: string; stack?: string; route?: string };
const isEntry = (b: unknown): b is Entry =>
  isPlain(b) && Object.keys(REQUIRED).every((k) => Object.hasOwn(b, k)) && Object.entries(b).every(([k, v]) => Object.hasOwn(FIELDS, k) && FIELDS[k](v));

async function sha256(s: string): Promise<string> {
  const d = new Uint8Array(await crypto.subtle.digest("SHA-256", new TextEncoder().encode(s)));
  return Array.from(d, (b) => b.toString(16).padStart(2, "0")).join("");
}

// shortcut: per instance, used only where the account has no rate limit binding; drop it once the binding is confirmed.
let windowStart = 0;
let inWindow = 0;
function instanceAllows(now: number): boolean {
  if (now - windowStart >= 60_000) [windowStart, inWindow] = [now, 0];
  return ++inWindow <= PER_MINUTE;
}

// POST /e. Any content type: navigator.sendBeacon sends text/plain, which needs no preflight.
async function ingest(req: Request, env: LogEnv): Promise<Response> {
  const origin = req.headers.get("Origin") ?? "";
  if (!env.ALLOWED_ORIGINS.split(",").includes(origin) && !LOCAL.test(origin)) return json({ error: "forbidden" }, 403);
  const read = await readJson(req, MAX_BODY);
  if (read instanceof Response) return read;
  const e = read.body;
  if (!isEntry(e)) return json({ error: "bad body" }, 400);
  const now = Date.now();
  // One key for everyone, so no address is used.
  const allowed = env.INGEST_LIMIT ? (await env.INGEST_LIMIT.limit({ key: "e" })).success : instanceAllows(now);
  if (!allowed) return json({ error: "rate limited" }, 429);

  const shape = messageShape(e.message);
  const stack = stackFrames(e.stack ?? "");
  const fingerprint = await sha256(JSON.stringify([e.build, e.channel, e.code, shape, stack.split("\n")[0]]));
  await env.LOG_DB.prepare(
    `INSERT INTO error_groups (fingerprint, code, message_shape, stack_sample, route, channel, build, first_seen, last_seen)
     VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
     ON CONFLICT(fingerprint) DO UPDATE SET count = count + 1, last_seen = excluded.last_seen,
       status = CASE status WHEN 'resolved' THEN 'open' ELSE status END`,
  )
    .bind(fingerprint, e.code, shape, stack || null, e.route ?? null, e.channel, e.build, now, now)
    .run();
  return json({ ok: true }, 202);
}

/** Digests are compared, so the time taken says nothing about the key. */
async function refuseReader(req: Request, env: LogEnv): Promise<Response | null> {
  if (!env.LOG_READ_KEY) return json({ error: "LOG_READ_KEY is not set" }, 503);
  const given = await sha256(req.headers.get("Authorization") ?? "");
  return given === (await sha256(`Bearer ${env.LOG_READ_KEY}`)) ? null : json({ error: "unauthorized" }, 401);
}

// GET /errors?status=&channel=&build=&limit=
async function list(url: URL, env: LogEnv): Promise<Response> {
  const limit = Number(url.searchParams.get("limit") ?? 50);
  if (!Number.isInteger(limit) || limit < 1 || limit > 100) return json({ error: "bad limit" }, 400);
  const keys = Object.keys(FILTERS).filter((k) => url.searchParams.has(k));
  const values = keys.map((k) => url.searchParams.get(k));
  const bad = keys.find((k, i) => !FILTERS[k](values[i]));
  if (bad) return json({ error: `bad ${bad}` }, 400);
  const where = keys.length ? `WHERE ${keys.map((k) => `${k} = ?`).join(" AND ")}` : "";
  const { results } = await env.LOG_DB.prepare(`SELECT * FROM error_groups ${where} ORDER BY last_seen DESC LIMIT ?`).bind(...values, limit).all();
  return json({ errors: results });
}

// PATCH /errors/<fingerprint> {status}
async function setStatus(req: Request, env: LogEnv, fingerprint: string): Promise<Response> {
  const read = await readJson(req, MAX_BODY);
  if (read instanceof Response) return read;
  const b = read.body;
  if (!isPlain(b) || Object.keys(b).join() !== "status" || !FILTERS.status(b.status)) return json({ error: "bad status" }, 400);
  const { meta } = await env.LOG_DB.prepare("UPDATE error_groups SET status = ? WHERE fingerprint = ?").bind(b.status, fingerprint).run();
  return meta.changes ? json({ ok: true }) : json({ error: "not found" }, 404);
}

async function route(req: Request, env: LogEnv): Promise<Response> {
  const url = new URL(req.url);
  const at = `${req.method} ${url.pathname}`;
  if (at === "GET /health") return json({ ok: true });
  if (at === "POST /e") return ingest(req, env);
  const fingerprint = /^PATCH \/errors\/([0-9a-f]{64})$/.exec(at)?.[1];
  if (at !== "GET /errors" && !fingerprint) return json({ error: "not found" }, 404);
  return (await refuseReader(req, env)) ?? (fingerprint ? setStatus(req, env, fingerprint) : list(url, env));
}

export default {
  async fetch(req: Request, env: LogEnv): Promise<Response> {
    try {
      return await route(req, env);
    } catch {
      return json({ error: "logs unavailable" }, 503);
    }
  },

  /** Daily: groups unseen for 30 days go, whatever their status. */
  async scheduled(_c: ScheduledController, env: LogEnv): Promise<void> {
    const old = Date.now() - KEEP_MS;
    const del = env.LOG_DB.prepare("DELETE FROM error_groups WHERE fingerprint IN (SELECT fingerprint FROM error_groups WHERE last_seen < ? LIMIT ?)").bind(old, PRUNE_BATCH);
    for (let i = 0; i < PRUNE_ROUNDS; i++) if ((await del.run()).meta.changes < PRUNE_BATCH) return;
  },
};
