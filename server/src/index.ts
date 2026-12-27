import { readDoc, type Env } from "./firestore";
import { verifyWsCaller } from "./auth";
import { loadTimetable, toIcs } from "./timetable";
import { handleShared } from "./shared_cache";
import { handleAnalyticsSummary, handleLearnDefaultsGet, handleLearnTagsGet, handleLearnTagsPost, handleTelemetryPost } from "./telemetry";

import { CAMPUSES as CAMPUS_LIST } from "./hub";

export { CampusHub } from "./hub";

const CAMPUSES = new Set(CAMPUS_LIST);

// CORS is added per request, after the cache, so cached bodies are origin-agnostic.
function withCors(res: Response, req: Request, env: Env): Response {
  const out = new Response(res.body, res);
  const origin = req.headers.get("Origin");
  if (origin && (env.ALLOWED_ORIGINS ?? "").split(",").map((s) => s.trim()).includes(origin)) {
    out.headers.set("Access-Control-Allow-Origin", origin);
    out.headers.set("Access-Control-Allow-Methods", "GET, POST, OPTIONS");
    out.headers.set("Access-Control-Allow-Headers", "Authorization, Content-Type, If-None-Match");
    out.headers.set("Access-Control-Expose-Headers", "ETag");
  }
  out.headers.append("Vary", "Origin");
  return out;
}

// Token rides in Sec-WebSocket-Protocol ("pointer, <idToken>"); the hub only ever sees the verified uid.
async function liveSocket(campus: string, req: Request, env: Env): Promise<Response> {
  if (!CAMPUSES.has(campus)) return new Response("not found", { status: 404 });
  if (req.headers.get("Upgrade") !== "websocket") return new Response("expected websocket", { status: 426 });
  // Students and owners only; any campus (owners and admins view other campuses), no Origin check.
  const caller = await verifyWsCaller(req, env);
  if (caller instanceof Response) return caller;
  const fwd = new Request(req);
  fwd.headers.set("X-Uid", caller.uid);
  fwd.headers.set("X-Email", caller.email); // never a caller's own header
  fwd.headers.set("Sec-WebSocket-Protocol", "pointer");
  return env.HUB.get(env.HUB.idFromName(campus)).fetch(fwd);
}

const HEAD_MEMO_MS = 60_000;
export const headMemo = new Map<string, { body: string; at: number }>();

/** The campus head doc as JSON text: isolate memo, then edge cache (60 s), then Firestore. Throws on a Firestore error. */
async function headDoc(campus: string, req: Request, env: Env, ctx: ExecutionContext): Promise<string> {
  const memo = headMemo.get(campus);
  if (memo && Date.now() - memo.at < HEAD_MEMO_MS) return memo.body;
  const cache = caches.default;
  const key = new Request(new URL(req.url).origin + `/heads/${campus}`);
  const hit = await cache.match(key);
  if (hit) {
    const body = await hit.text();
    headMemo.set(campus, { body, at: Date.now() });
    return body;
  }
  const body = JSON.stringify((await readDoc(`heads/${campus}`, env)) ?? {});
  headMemo.set(campus, { body, at: Date.now() });
  // The edge copy lives 60 s; the browser is told max-age=0 so it always asks the edge.
  ctx.waitUntil(
    cache.put(key, new Response(body, { headers: { "Content-Type": "application/json", "Cache-Control": "public, max-age=60" } }))
  );
  return body;
}

// /timetable/<campus>.json and /calendar/<campus>.ics: built from Firestore, memoized per isolate
// and cached at the edge, like /heads. 404 (not published) is never cached.
const BUILT_MEMO_MS = 300_000;
export const builtMemo = new Map<string, { body: string; at: number; headers: Record<string, string> }>();

async function built(
  req: Request, env: Env, ctx: ExecutionContext, campus: string, kind: "json" | "ics",
): Promise<Response> {
  const path = kind === "json" ? `/timetable/${campus}.json` : `/calendar/${campus}.ics`;
  const reply = (body: string, headers: Record<string, string>) => {
    if (headers.etag && req.headers.get("If-None-Match") === headers.etag) {
      return withCors(new Response(null, { status: 304, headers }), req, env);
    }
    return withCors(new Response(body, { headers }), req, env);
  };
  const memo = builtMemo.get(path);
  if (memo && Date.now() - memo.at < BUILT_MEMO_MS) return reply(memo.body, memo.headers);
  const cache = caches.default;
  const key = new Request(new URL(req.url).origin + path);
  const hit = await cache.match(key);
  if (hit) {
    const headers = Object.fromEntries(hit.headers);
    const body = await hit.text();
    builtMemo.set(path, { body, at: Date.now(), headers });
    return reply(body, headers);
  }
  // The timetable counter in the head doc says whether the build below can have changed: its edge copy is keyed by it.
  let m: unknown;
  try {
    m = (JSON.parse(await headDoc(campus, req, env, ctx)) as any)?.v?.timetable;
  } catch {}
  const mKey = typeof m === "number" ? new Request(new URL(req.url).origin + `${path}?m=${m}`) : null;
  if (mKey) {
    const mHit = await cache.match(mKey);
    if (mHit) {
      const headers = Object.fromEntries(mHit.headers);
      headers["cache-control"] = kind === "json" ? "public, max-age=300" : "public, max-age=3600"; // the week is for the edge only
      const body = await mHit.text();
      builtMemo.set(path, { body, at: Date.now(), headers });
      ctx.waitUntil(cache.put(key, new Response(body, { headers })));
      return reply(body, headers);
    }
  }
  let tt;
  try {
    tt = await loadTimetable(campus, env);
  } catch {
    return withCors(new Response("upstream error", { status: 502 }), req, env);
  }
  if (!tt) {
    return withCors(new Response('{"error":"not published"}', { status: 404, headers: { "Content-Type": "application/json" } }), req, env);
  }
  const headers: Record<string, string> =
    kind === "json"
      ? { "content-type": "application/json", "cache-control": "public, max-age=300", etag: `"${tt.marker}"` }
      : { "content-type": "text/calendar; charset=utf-8", "cache-control": "public, max-age=3600" };
  const body = kind === "json" ? JSON.stringify(tt) : await toIcs(tt);
  builtMemo.set(path, { body, at: Date.now(), headers });
  ctx.waitUntil(cache.put(key, new Response(body, { headers })));
  if (mKey) ctx.waitUntil(cache.put(mKey, new Response(body, { headers: { ...headers, "cache-control": "public, max-age=604800" } })));
  return reply(body, headers);
}

/** The authenticated routes (`auth.ts`): read shield, telemetry, learning, owner summary. Null = not one of them. */
async function route(path: string, req: Request, env: Env, ctx: ExecutionContext): Promise<Response | null> {
  if (req.method === "POST") {
    if (path === "/t") return handleTelemetryPost(req, env, ctx);
    if (path === "/learn/tags") return handleLearnTagsPost(req, env);
    return null;
  }
  if (req.method !== "GET") return null;
  const shared = path.match(/^\/shared\/([^/]+)\/([^/]+)$/);
  if (shared) {
    const campus = shared[2];
    return handleShared(req, env, shared[1], campus, async () => JSON.parse(await headDoc(campus, req, env, ctx)) as Record<string, unknown>);
  }
  const learn = path.match(/^\/learn\/(tags|defaults)\/([^/]+)$/);
  if (learn) return learn[1] === "tags" ? handleLearnTagsGet(req, env, learn[2]) : handleLearnDefaultsGet(req, env, learn[2]);
  if (path === "/analytics/summary") return handleAnalyticsSummary(req, env);
  return null;
}

export default {
  async fetch(req: Request, env: Env, ctx: ExecutionContext): Promise<Response> {
    if (req.method === "OPTIONS") return withCors(new Response(null, { status: 204 }), req, env);
    const path = new URL(req.url).pathname;
    const live = req.method === "GET" ? path.match(/^\/live\/([^/]+)$/) : null;
    if (live) return liveSocket(live[1], req, env);
    const routed = await route(path, req, env, ctx);
    if (routed) return withCors(routed, req, env);
    const b = req.method === "GET" ? new URL(req.url).pathname.match(/^\/(?:timetable\/([^/]+)\.json|calendar\/([^/]+)\.ics)$/) : null;
    if (b) {
      const campus = b[1] ?? b[2];
      if (!CAMPUSES.has(campus)) return withCors(new Response("not found", { status: 404 }), req, env);
      return built(req, env, ctx, campus, b[1] ? "json" : "ics");
    }
    const m = req.method === "GET" ? new URL(req.url).pathname.match(/^\/heads\/([^/]+)$/) : null;
    if (!m || !CAMPUSES.has(m[1])) return withCors(new Response("not found", { status: 404 }), req, env);

    let body: string;
    try {
      body = await headDoc(m[1], req, env, ctx);
    } catch {
      return withCors(new Response("upstream error", { status: 502 }), req, env);
    }
    return withCors(
      new Response(body, { headers: { "Content-Type": "application/json", "Cache-Control": "max-age=0" } }),
      req,
      env,
    );
  },
};
