// Read shield for shared campus docs: one Firestore read per marker move, then the isolate memo and the
// campus hub's SQLite serve every caller until the head's marker moves again.
import { readDoc, runCollectionGroupQuery, type Env } from "./firestore";
import { CAMPUSES, hashOf, type CampusHub } from "./hub";
import { canReadCampus, verifyBearer } from "./auth";

type Cached = { marker: string; body: string; updatedAt: number };
/** The marker the served body was saved under. The app keeps this one, not the marker it expected: a copy may be a
 *  minute or two behind the head (the head's own caches), and must then be asked for again. */
export const MARKER_HEADER = "X-Pointer-Marker";
export const sharedMemo = new Map<string, Cached>();

export const SHARED_KINDS = new Set(["notices", "resources", "leaderboard", "reviews-index", "schemes"]);
// kind -> [Firestore collection holding `<campus>`, head `v` marker]
const DOC_KINDS: Record<string, [string, string]> = {
  notices: ["notices", "notices"],
  resources: ["resourceVersions", "resources"],
  leaderboard: ["leaderboard", "leaderboard"],
  "reviews-index": ["reviewIndex", "reviews"],
};
const TERM = /^[A-Za-z0-9_-]{1,32}$/;
const DEPT = /^[A-Z]{2,5}$/;

export const getHubStub = (env: Env, campus: string) =>
  env.HUB.get(env.HUB.idFromName(campus)) as unknown as Pick<CampusHub, "getCached" | "putCached">;

const text = (body: string, status: number) => new Response(body, { status });

/** RFC 9110 §13.1.2 / §8.8.3.2 weak comparison for If-None-Match (`*`, comma lists, weak `W/` prefix). */
export function etagMatches(header: string | null, etag: string): boolean {
  if (!header) return false;
  const stripWeak = (t: string) => (t.startsWith("W/") ? t.slice(2) : t);
  const target = stripWeak(etag.trim());
  const parts = header.match(/\*|(?:W\/)?"(?:\\.|[^"\\])*"|[^,\s]+/g) ?? [];
  return parts.some((p) => {
    const t = p.trim();
    return t === "*" || stripWeak(t) === target;
  });
}

function matchesDept(item: unknown, dept: string): boolean {
  if (!item || typeof item !== "object") return false;
  const o = item as Record<string, unknown>;
  if (typeof o.department === "string" && o.department.trim().toUpperCase() === dept) return true;
  const course = typeof o.courseId === "string" ? o.courseId : typeof o.course === "string" ? o.course : "";
  const prefix = course.trim().toUpperCase().split(/[\s_-]/)[0];
  return prefix === dept;
}

export async function handleShared(
  req: Request,
  env: Env,
  kind: string,
  campus: string,
  headDoc: () => Promise<Record<string, unknown>>,
): Promise<Response> {
  if (!CAMPUSES.includes(campus) || !SHARED_KINDS.has(kind)) return text("not found", 404);
  const caller = await verifyBearer(req, env);
  if (caller instanceof Response) return caller;
  if (!canReadCampus(caller, campus)) return text("forbidden", 403);
  const url = new URL(req.url);
  const term = kind === "schemes" ? url.searchParams.get("term") ?? "" : "";
  const deptParam = kind === "schemes" ? url.searchParams.get("dept") : null;
  if (kind === "schemes" && !TERM.test(term)) return text("bad term", 400);
  if (kind === "schemes" && deptParam !== null && !DEPT.test(deptParam)) return text("bad dept", 400);

  let head: Record<string, unknown>;
  try {
    head = await headDoc();
  } catch {
    return text("upstream error", 502);
  }

  let key: string, marker: string, load: () => Promise<unknown>;
  if (kind === "schemes") {
    const offerings = (head.offerings ?? {}) as Record<string, unknown>;
    const mine = Object.entries(offerings).filter(([k]) => k.endsWith(`|${term}`)).sort(([a], [b]) => (a < b ? -1 : a > b ? 1 : 0));
    key = `shared:schemes:${campus}:${term}`;
    marker = mine.length ? String(hashOf(mine)) : "0";
    load = async () => {
      const rows = await runCollectionGroupQuery("offerings", [{ field: "campus", value: campus }, { field: "term", value: term }], env);
      return { term, campus, items: rows.map((r) => r.data) };
    };
  } else {
    const [collection, field] = DOC_KINDS[kind];
    key = `shared:${kind}:${campus}`;
    marker = String((head.v as Record<string, unknown> | undefined)?.[field] ?? 0);
    load = async () => (await readDoc(`${collection}/${campus}`, env)) ?? {};
  }

  let hit = sharedMemo.get(key);
  if (hit?.marker !== marker) {
    const hub = getHubStub(env, campus);
    const stored = await hub.getCached(key).catch(() => null);
    if (stored?.marker === marker) hit = stored;
    else {
      try {
        hit = { marker, body: JSON.stringify(await load()), updatedAt: Date.now() };
      } catch {
        return text("upstream error", 502);
      }
      await hub.putCached(key, marker, hit.body).catch(() => {}); // a failed store only costs the next isolate a read
    }
    sharedMemo.set(key, hit);
  }

  const etag = `"${kind}:${campus}${kind === "schemes" ? ":" + term + (deptParam ? ":" + deptParam : "") : ""}:${hit.marker}"`;
  const headers = {
    "Content-Type": "application/json", "Cache-Control": "private, max-age=0", ETag: etag, [MARKER_HEADER]: hit.marker,
  };
  if (etagMatches(req.headers.get("If-None-Match"), etag)) return new Response(null, { status: 304, headers });
  if (kind === "schemes" && deptParam) {
    try {
      const parsed = JSON.parse(hit.body) as { items?: unknown[]; [k: string]: unknown };
      const items = Array.isArray(parsed.items) ? parsed.items.filter((it) => matchesDept(it, deptParam)) : [];
      return new Response(JSON.stringify({ ...parsed, items }), { headers });
    } catch {
      return text("upstream error", 502);
    }
  }
  return new Response(hit.body, { headers });
}
