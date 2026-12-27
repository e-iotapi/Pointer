// Read shield for shared campus docs: one Firestore read per marker move, then the isolate memo and the
// campus hub's SQLite serve every caller until the head's marker moves again.
import { readDoc, runCollectionGroupQuery, type Env } from "./firestore";
import { CAMPUSES, hashOf, type CampusHub } from "./hub";
import { canReadCampus, verifyBearer } from "./auth";

type Cached = { marker: string; body: string; updatedAt: number };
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

export const getHubStub = (env: Env, campus: string) =>
  env.HUB.get(env.HUB.idFromName(campus)) as unknown as Pick<CampusHub, "getCached" | "putCached">;

const text = (body: string, status: number) => new Response(body, { status });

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
  const term = kind === "schemes" ? new URL(req.url).searchParams.get("term") ?? "" : "";
  if (kind === "schemes" && !TERM.test(term)) return text("bad term", 400);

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

  const etag = `"${kind}:${campus}${kind === "schemes" ? ":" + term : ""}:${marker}"`;
  const headers = { "Content-Type": "application/json", "Cache-Control": "private, max-age=0", ETag: etag };
  if (req.headers.get("If-None-Match") === etag) return new Response(null, { status: 304, headers });
  return new Response(hit.body, { headers });
}
