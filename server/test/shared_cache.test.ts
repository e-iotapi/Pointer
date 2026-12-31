import { describe, it, expect, vi, beforeEach } from "vitest";
import worker, { headMemo } from "../src/index";
import { readDoc, runCollectionGroupQuery } from "../src/firestore";
import { sharedMemo, etagMatches } from "../src/shared_cache";
import { fakeHub } from "./d1";
import { student } from "./accounts";

vi.mock("../src/firestore", () => ({ readDoc: vi.fn(), runCollectionGroupQuery: vi.fn() }));
const verify = vi.hoisted(() => vi.fn());
vi.mock("../src/token", () => ({ verifyIdToken: verify }));

const GOA = student("goa"), HYD = student("hyderabad");
const ctx = { waitUntil: (p: Promise<unknown>) => void p.catch(() => {}) } as unknown as ExecutionContext;
let hubs: Record<string, ReturnType<typeof fakeHub>>;
let env: any;
let head: Record<string, unknown>;

const as = (email: string) => verify.mockResolvedValue({ uid: "u1", email, emailVerified: true });
const call = (path: string, headers: Record<string, string> = { Authorization: "Bearer tok" }) =>
  worker.fetch(new Request("https://w.example" + path, { headers }), env, ctx);

beforeEach(() => {
  headMemo.clear();
  sharedMemo.clear();
  verify.mockReset();
  vi.mocked(readDoc).mockReset();
  vi.mocked(runCollectionGroupQuery).mockReset();
  vi.stubGlobal("caches", { default: { match: async () => undefined, put: async () => {} } });
  hubs = { goa: fakeHub(), hyderabad: fakeHub(), pilani: fakeHub() };
  env = {
    PROJECT_ID: "p",
    FIREBASE_SA: "{}",
    ALLOWED_ORIGINS: "https://a.example",
    OWNER_EMAILS: "owner@gmail.com",
    HUB: { idFromName: (n: string) => n, get: (id: string) => hubs[id] },
  };
  head = { v: { notices: 2, resources: 5, leaderboard: 1, reviews: 7 } };
  vi.mocked(readDoc).mockImplementation(async (path: string) => (path.startsWith("heads/") ? head : { path }));
  as(GOA);
});

/** Firestore reads other than the head. */
const docReads = () => vi.mocked(readDoc).mock.calls.filter(([p]) => !p.startsWith("heads/")).map(([p]) => p);

/** Hub writes other than the head's own row. */
const sharedPuts = () => hubs.goa.putCached.mock.calls.map(([k]) => k).filter((k) => !k.startsWith("head:"));
/** A minute passes: neither the isolate nor the hub still holds the old head. */
const headAges = () => {
  headMemo.clear();
  hubs.goa.rows.delete("head:goa");
};

describe("GET /shared/<kind>/<campus>: access", () => {
  it("401s without a bearer or with a bad token, 403s a stranger, 404s an unknown kind or campus", async () => {
    expect((await call("/shared/notices/goa", {})).status).toBe(401);
    verify.mockRejectedValueOnce(new Error("bad"));
    expect((await call("/shared/notices/goa")).status).toBe(401);
    as("someone@gmail.com");
    expect((await call("/shared/notices/goa")).status).toBe(403);
    as(GOA);
    expect((await call("/shared/marks/goa")).status).toBe(404);
    expect((await call("/shared/notices/dubai")).status).toBe(404);
    expect(docReads()).toEqual([]);
  });

  it("403s a student reading another campus; an owner reads any campus", async () => {
    as(HYD);
    expect((await call("/shared/notices/goa")).status).toBe(403);
    as("Owner@Gmail.com");
    const r = await call("/shared/notices/hyderabad");
    expect(r.status).toBe(200);
    expect(await r.json()).toEqual({ path: "notices/hyderabad" });
  });

  it("CORS wraps the new routes, errors included, and exposes ETag", async () => {
    const r = await call("/shared/notices/goa", { Origin: "https://a.example" });
    expect(r.status).toBe(401);
    expect(r.headers.get("Access-Control-Allow-Origin")).toBe("https://a.example");
    expect(r.headers.get("Access-Control-Expose-Headers")).toBe("ETag, X-Pointer-Marker");
    expect(r.headers.get("Access-Control-Allow-Headers")).toContain("If-None-Match");
  });
});

describe("GET /shared/<kind>/<campus>: doc kinds", () => {
  const kinds: [string, string, string][] = [
    ["notices", "notices/goa", "notices"],
    ["resources", "resourceVersions/goa", "resources"],
    ["leaderboard", "leaderboard/goa", "leaderboard"],
    ["reviews-index", "reviewIndex/goa", "reviews"],
  ];

  for (const [kind, doc, field] of kinds) {
    it(`${kind}: one read per marker, then the isolate memo, then the hub's SQLite`, async () => {
      const a = await call(`/shared/${kind}/goa`);
      expect(a.status).toBe(200);
      expect(await a.json()).toEqual({ path: doc });
      expect(a.headers.get("Cache-Control")).toBe("private, max-age=0");
      const marker = String((head.v as Record<string, number>)[field]);
      expect(a.headers.get("ETag")).toBe(`"${kind}:goa:${marker}"`);
      expect(hubs.goa.putCached).toHaveBeenCalledWith(`shared:${kind}:goa`, marker, JSON.stringify({ path: doc }));
      await call(`/shared/${kind}/goa`); // isolate memo
      expect(docReads()).toEqual([doc]);
      sharedMemo.clear(); // a new isolate: the hub's SQLite answers
      await call(`/shared/${kind}/goa`);
      expect(hubs.goa.getCached).toHaveBeenCalledWith(`shared:${kind}:goa`);
      expect(docReads()).toEqual([doc]);
      (head.v as Record<string, number>)[field] += 1; // the marker moves
      headAges();
      const b = await call(`/shared/${kind}/goa`);
      expect(b.headers.get("ETag")).toBe(`"${kind}:goa:${Number(marker) + 1}"`);
      expect(docReads()).toEqual([doc, doc]);
      expect(hubs.goa.rows.get(`shared:${kind}:goa`)!.marker).toBe(String(Number(marker) + 1));
    });
  }

  it("names the marker of the copy it serves, while the head has already moved on", async () => {
    const first = await call("/shared/notices/goa");
    expect(first.headers.get("X-Pointer-Marker")).toBe("2");
    (head.v as Record<string, number>).notices = 3; // a post; this isolate still holds the head it read before it
    const behind = await call("/shared/notices/goa");
    expect(behind.headers.get("X-Pointer-Marker")).toBe("2");
    // The same for an app that already has that copy.
    const same = await call("/shared/notices/goa", { Authorization: "Bearer tok", "If-None-Match": behind.headers.get("ETag")! });
    expect([same.status, same.headers.get("X-Pointer-Marker")]).toEqual([304, "2"]);
    // Another isolate, whose head comes from the hub's saved row: still the old one, still said so.
    headMemo.clear();
    sharedMemo.clear();
    expect(hubs.goa.rows.has("head:goa")).toBe(true);
    expect((await call("/shared/notices/goa")).headers.get("X-Pointer-Marker")).toBe("2");
    expect(docReads()).toEqual(["notices/goa"]);
    // The minute is over: the new head, a new read and its marker.
    headAges();
    const now = await call("/shared/notices/goa");
    expect(now.headers.get("X-Pointer-Marker")).toBe("3");
    expect(docReads()).toEqual(["notices/goa", "notices/goa"]);
  });

  it("an isolate behind another one serves the body under the marker it knew, never a later one", async () => {
    await call("/shared/notices/goa"); // saved under 2
    (head.v as Record<string, number>).notices = 3;
    headAges();
    sharedMemo.clear();
    await call("/shared/notices/goa"); // saved under 3 by an isolate with the new head
    // This isolate still has the old head: it finds a row of another marker and reads the document itself.
    headMemo.set("goa", { body: JSON.stringify({ v: { notices: 2 } }), at: Date.now() });
    sharedMemo.clear();
    const r = await call("/shared/notices/goa");
    expect(r.headers.get("X-Pointer-Marker")).toBe("2");
  });

  it("an absent marker caches under 0 and a missing doc answers {}", async () => {
    head = {};
    vi.mocked(readDoc).mockImplementation(async (p: string) => (p.startsWith("heads/") ? head : null));
    as(student("pilani"));
    const r = await call("/shared/notices/pilani");
    expect(await r.json()).toEqual({});
    expect(r.headers.get("ETag")).toBe('"notices:pilani:0"');
    expect(hubs.pilani.rows.get("shared:notices:pilani")).toMatchObject({ marker: "0", body: "{}" });
  });

  it("If-None-Match handles exact, weak W/, comma lists, wildcard, and rejects lowercase w/ or mismatches", async () => {
    const etag = (await call("/shared/notices/goa")).headers.get("ETag")!;
    const r = await call("/shared/notices/goa", { Authorization: "Bearer tok", "If-None-Match": etag });
    expect(r.status).toBe(304);
    expect(r.headers.get("ETag")).toBe(etag);
    expect(await r.text()).toBe("");
    expect((await call("/shared/notices/goa", { Authorization: "Bearer tok", "If-None-Match": `W/${etag}` })).status).toBe(304);
    expect((await call("/shared/notices/goa", { Authorization: "Bearer tok", "If-None-Match": `"old", W/${etag}, "other"` })).status).toBe(304);
    expect((await call("/shared/notices/goa", { Authorization: "Bearer tok", "If-None-Match": "*" })).status).toBe(304);
    expect((await call("/shared/notices/goa", { Authorization: "Bearer tok", "If-None-Match": '"old"' })).status).toBe(200);
    expect(etagMatches(`"a,b", W/"x"`, '"x"')).toBe(true);
    expect(etagMatches('w/"x"', '"x"')).toBe(false); // RFC 9110 weak indicator is case-sensitive
    expect(etagMatches(null, '"x"')).toBe(false);
  });

  it("502s on a Firestore error and caches nothing; a head error 502s too", async () => {
    vi.mocked(readDoc).mockImplementation(async (p: string) => {
      if (p.startsWith("heads/")) return head;
      throw new Error("boom");
    });
    const r = await call("/shared/leaderboard/goa");
    expect(r.status).toBe(502);
    expect(await r.text()).toBe("upstream error");
    expect(sharedPuts()).toEqual([]);
    expect(sharedMemo.size).toBe(0);
    headAges();
    vi.mocked(readDoc).mockRejectedValue(new Error("down"));
    expect((await call("/shared/leaderboard/goa")).status).toBe(502);
  });

  it("a failed hub store still answers", async () => {
    hubs.goa.putCached.mockRejectedValue(new Error("too big"));
    expect((await call("/shared/notices/goa")).status).toBe(200);
  });
});

describe("GET /shared/schemes/<campus>?term=", () => {
  beforeEach(() => {
    head = { v: {}, offerings: { "CS F372|2026-1": 3, "MATH F111|2026-1": 1, "CS F372|2025-2": 9 } };
    vi.mocked(runCollectionGroupQuery).mockResolvedValue([
      { id: "a", path: "x/a", data: { course: "CS F372" } },
      { id: "b", path: "x/b", data: { course: "MATH F111" } },
    ]);
  });

  it("400s a missing or bad term", async () => {
    expect((await call("/shared/schemes/goa")).status).toBe(400);
    expect((await call("/shared/schemes/goa?term=a%7Cb")).status).toBe(400);
    expect((await call(`/shared/schemes/goa?term=${"x".repeat(33)}`)).status).toBe(400);
    expect(runCollectionGroupQuery).not.toHaveBeenCalled();
  });

  it("queries offerings by campus and term, and keys the cache by a hash of that term's offerings", async () => {
    const r = await call("/shared/schemes/goa?term=2026-1");
    expect(r.status).toBe(200);
    expect(await r.json()).toEqual({ term: "2026-1", campus: "goa", items: [{ course: "CS F372" }, { course: "MATH F111" }] });
    expect(runCollectionGroupQuery).toHaveBeenCalledWith(
      "offerings",
      [{ field: "campus", value: "goa" }, { field: "term", value: "2026-1" }],
      env,
    );
    const etag = r.headers.get("ETag")!;
    expect(etag).toMatch(/^"schemes:goa:2026-1:\d+"$/);
    expect(sharedPuts()).toEqual(["shared:schemes:goa:2026-1"]);

    // Same offerings in another key order: same marker, no new query.
    sharedMemo.clear();
    headAges();
    head = { v: {}, offerings: { "CS F372|2025-2": 1, "MATH F111|2026-1": 1, "CS F372|2026-1": 3 } };
    expect((await call("/shared/schemes/goa?term=2026-1")).headers.get("ETag")).toBe(etag);
    expect(runCollectionGroupQuery).toHaveBeenCalledTimes(1); // another term's move changes nothing

    headAges();
    head = { v: {}, offerings: { "CS F372|2026-1": 4, "MATH F111|2026-1": 1 } };
    expect((await call("/shared/schemes/goa?term=2026-1")).headers.get("ETag")).not.toBe(etag);
    expect(runCollectionGroupQuery).toHaveBeenCalledTimes(2);
  });

  it("502s on a query error without caching", async () => {
    vi.mocked(runCollectionGroupQuery).mockRejectedValue(new Error("boom"));
    expect((await call("/shared/schemes/goa?term=2026-1")).status).toBe(502);
    expect(sharedPuts()).toEqual([]);
  });

  it("filters by &dept= server-side from the single cached term payload, includes dept in ETag, and 400s invalid dept", async () => {
    vi.mocked(runCollectionGroupQuery).mockResolvedValue([
      { id: "a", path: "x/a", data: { courseId: "CS F372" } },
      { id: "b", path: "x/b", data: { course: "MATH F111" } },
      { id: "c", path: "x/c", data: { courseId: "BITS F111", department: "CS" } },
      { id: "d", path: "x/d", data: { courseId: "CSM F100" } },
    ]);
    expect((await call("/shared/schemes/goa?term=2026-1&dept=cs")).status).toBe(400);
    expect((await call("/shared/schemes/goa?term=2026-1&dept=")).status).toBe(400);
    expect((await call("/shared/schemes/goa?term=2026-1&dept=A")).status).toBe(400);
    expect((await call("/shared/schemes/goa?term=2026-1&dept=TOOLONG")).status).toBe(400);
    expect(runCollectionGroupQuery).not.toHaveBeenCalled();

    const full = await call("/shared/schemes/goa?term=2026-1");
    const cs = await call("/shared/schemes/goa?term=2026-1&dept=CS");
    const math = await call("/shared/schemes/goa?term=2026-1&dept=MATH");
    expect(runCollectionGroupQuery).toHaveBeenCalledTimes(1); // single Firestore query for all depts
    expect(sharedPuts()).toEqual(["shared:schemes:goa:2026-1"]);

    expect(cs.status).toBe(200);
    expect(await cs.json()).toEqual({
      term: "2026-1",
      campus: "goa",
      items: [{ courseId: "CS F372" }, { courseId: "BITS F111", department: "CS" }],
    });
    expect(await math.json()).toEqual({
      term: "2026-1",
      campus: "goa",
      items: [{ course: "MATH F111" }],
    });
    const fullEtag = full.headers.get("ETag")!;
    const csEtag = cs.headers.get("ETag")!;
    const mathEtag = math.headers.get("ETag")!;
    expect(csEtag).toMatch(/^"schemes:goa:2026-1:CS:\d+"$/);
    expect(csEtag).not.toBe(fullEtag);
    expect(csEtag).not.toBe(mathEtag);
    expect((await call("/shared/schemes/goa?term=2026-1&dept=CS", { Authorization: "Bearer tok", "If-None-Match": `W/${csEtag}` })).status).toBe(304);
  });
});
