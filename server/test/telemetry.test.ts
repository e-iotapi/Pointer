import { describe, it, expect, vi, beforeEach, afterEach } from "vitest";
import worker from "../src/index";
import { hmacHex, istDay, resetTelemetryCaches, scrubProps } from "../src/telemetry";
import { fakeD1, fakeHub } from "./d1";
import { student } from "./accounts";

vi.mock("../src/firestore", () => ({ readDoc: vi.fn() }));
const verify = vi.hoisted(() => vi.fn());
vi.mock("../src/token", () => ({ verifyIdToken: verify }));

const GOA = student("goa"), HYD = student("hyderabad"), OWNER = "owner@gmail.com";
const T0 = Date.UTC(2026, 11, 27, 6, 0); // 11:30 IST
let d1: ReturnType<typeof fakeD1>;
let hubs: Record<string, ReturnType<typeof fakeHub>>;
let env: any;
let waits: Promise<unknown>[];
let ctx: ExecutionContext;
let posthog: ReturnType<typeof vi.fn>;

const as = (email: string, uid = "uid-1") => verify.mockResolvedValue({ uid, email, emailVerified: true });
const req = (method: string, path: string, body?: unknown, headers: Record<string, string> = {}) =>
  worker.fetch(
    new Request("https://w.example" + path, {
      method,
      headers: { Authorization: "Bearer tok", "Content-Type": "application/json", ...headers },
      body: body === undefined ? undefined : typeof body === "string" ? body : JSON.stringify(body),
    }),
    env,
    ctx,
  );
const post = (path: string, body: unknown, headers?: Record<string, string>) => req("POST", path, body, headers);
const get = (path: string) => req("GET", path);
const read = async (r: Promise<Response>): Promise<any> => (await r).json();
const rows = (sql: string, ...p: any[]): any[] => d1.raw.prepare(sql).all(...p).map((r) => ({ ...r }));
const ev = (over: object = {}) => ({ event: "screen_view", name: "home", ...over });

beforeEach(() => {
  vi.useFakeTimers({ toFake: ["Date"] });
  vi.setSystemTime(T0);
  resetTelemetryCaches();
  verify.mockReset();
  as(GOA);
  d1 = fakeD1();
  hubs = { goa: fakeHub(), hyderabad: fakeHub(), pilani: fakeHub() };
  env = {
    PROJECT_ID: "cgpa-calculator-fb90c",
    FIREBASE_SA: "{}",
    OWNER_EMAILS: OWNER,
    DB: d1.db,
    ANON_HMAC_SECRET: "s3cret",
    HUB: { idFromName: (n: string) => n, get: (id: string) => hubs[id] },
  };
  waits = [];
  ctx = { waitUntil: (p: Promise<unknown>) => void waits.push(p) } as unknown as ExecutionContext;
  posthog = vi.fn(async () => new Response("ok"));
  vi.stubGlobal("fetch", posthog);
});
afterEach(() => {
  vi.useRealTimers();
  vi.unstubAllGlobals();
});

describe("helpers", () => {
  it("istDay is the date in India", () => {
    expect(istDay(Date.UTC(2026, 11, 27, 18, 29))).toBe("2026-12-27");
    expect(istDay(Date.UTC(2026, 11, 27, 18, 30))).toBe("2026-12-28");
  });

  it("hmacHex is a 64-char hex HMAC-SHA256", async () => {
    // RFC 4231 test case 2
    expect(await hmacHex("Jefe", "what do ya want for nothing?")).toBe("5bdcc146bf60754e6a042426089575c75a003f089d2739839dec58b964ec3843");
  });

  it("scrubProps keeps safe scalars only and caps at 512 bytes", () => {
    expect(scrubProps(null)).toEqual({});
    expect(scrubProps([1])).toEqual({});
    expect(
      scrubProps({
        email: "x", user_uid: "u", displayName: "n", grade: "A", marks: 9, score: 1, idToken: "t", authKey: "a", secret: 1, password: 1,
        ok: "fine", n: 3, b: true, z: null, inf: Infinity, obj: {}, arr: [], at: "a@b", long: "x".repeat(121), "bad key": 1,
      }),
    ).toEqual({ ok: "fine", n: 3, b: true, z: null });
    const big = Object.fromEntries(Array.from({ length: 20 }, (_, i) => [`k${String(i).padStart(2, "0")}`, "v".repeat(40)]));
    const out = scrubProps(big);
    expect(new TextEncoder().encode(JSON.stringify(out)).byteLength).toBeLessThanOrEqual(512);
    expect(Object.keys(out)).toEqual(Object.keys(big).slice(0, Object.keys(out).length)); // the trailing keys went
    expect(Object.keys(out).length).toBeGreaterThan(5);
  });
});

describe("POST /t", () => {
  it("401s without a token, 403s a stranger, 503s without D1 or the secret", async () => {
    expect((await post("/t", { events: [ev()] }, { Authorization: "" })).status).toBe(401);
    as("someone@gmail.com");
    expect((await post("/t", { events: [ev()] })).status).toBe(403);
    as(GOA);
    env.DB = undefined;
    expect((await post("/t", { events: [ev()] })).status).toBe(503);
    env.DB = d1.db;
    env.ANON_HMAC_SECRET = undefined;
    expect((await post("/t", { events: [ev()] })).status).toBe(503);
  });

  it("413s a body over 16 KB, by Content-Length or by bytes read", async () => {
    expect((await post("/t", { events: [ev()] }, { "Content-Length": "16385" })).status).toBe(413);
    const pad = "x".repeat(16_400);
    expect((await post("/t", { events: [ev()], pad })).status).toBe(413);
    expect(rows("SELECT * FROM telemetry_events")).toEqual([]);
  });

  it("400s bad JSON, no events, over 30, an unknown event or a bad name, and stores none of the batch", async () => {
    expect((await post("/t", "{nope")).status).toBe(400);
    expect((await post("/t", { events: [] })).status).toBe(400);
    expect((await post("/t", { events: Array.from({ length: 31 }, () => ev()) })).status).toBe(400);
    expect((await post("/t", { events: [ev(), ev({ event: "pageview" })] })).status).toBe(400);
    expect((await post("/t", { events: [ev({ name: "Home Screen" })] })).status).toBe(400);
    expect((await post("/t", { events: [ev({ name: "x".repeat(65) })] })).status).toBe(400);
    expect(rows("SELECT * FROM telemetry_events")).toEqual([]);
  });

  it("stores events with a daily anon id, scrubbed props and clean metadata, and counts telemetry_daily", async () => {
    const r = await post("/t", {
      events: [ev({ props: { email: GOA, tab: "cgpa", note: GOA, uid: "uid-1" } }), ev(), ev({ event: "action", name: "cgpa.save" })],
      batch: "2024",
      prog: "A7",
      app_channel: "beta",
      platform: "ios-hacked",
    });
    expect(r.status).toBe(202);
    expect(await r.json()).toEqual({ accepted: 3 });
    expect(d1.batches[0]).toHaveLength(6);
    const events = rows("SELECT * FROM telemetry_events ORDER BY id");
    const anon = await hmacHex("s3cret", "uid-1:2026-12-27");
    expect(events[0]).toMatchObject({
      ts: T0, day: "2026-12-27", anon_id: anon, campus: "goa", batch: "2024", prog: "A7", app_channel: "beta", platform: null,
      event: "screen_view", name: "home", props: '{"tab":"cgpa"}',
    });
    expect(events[1].props).toBeNull();
    const all = JSON.stringify(events);
    expect(all).not.toContain(GOA);
    expect(all).not.toContain("uid-1");
    expect(rows("SELECT day, campus, event, name, count FROM telemetry_daily ORDER BY event")).toEqual([
      { day: "2026-12-27", campus: "goa", event: "action", name: "cgpa.save", count: 1 },
      { day: "2026-12-27", campus: "goa", event: "screen_view", name: "home", count: 2 },
    ]);
  });

  it("the anon id is stable within an IST day and rotates the next day", async () => {
    await post("/t", { events: [ev()] });
    await post("/t", { events: [ev()] });
    vi.setSystemTime(T0 + 86_400_000);
    await post("/t", { events: [ev()] });
    const ids = rows("SELECT anon_id FROM telemetry_events ORDER BY id").map((r) => r.anon_id);
    expect(ids[0]).toBe(ids[1]);
    expect(ids[2]).not.toBe(ids[0]);
    as(GOA, "uid-2");
    await post("/t", { events: [ev()] });
    expect(rows("SELECT anon_id FROM telemetry_events ORDER BY id").at(-1)!.anon_id).not.toBe(ids[2]);
  });

  it("campus: a student's own (body ignored); an owner may name one, defaults to goa, 400 on a bad one", async () => {
    await post("/t", { events: [ev()], campus: "pilani" });
    as(OWNER);
    await post("/t", { events: [ev()], campus: "hyderabad" });
    await post("/t", { events: [ev()] });
    expect((await post("/t", { events: [ev()], campus: "mars" })).status).toBe(400);
    expect(rows("SELECT campus FROM telemetry_events ORDER BY id").map((r) => r.campus)).toEqual(["goa", "hyderabad", "goa"]);
  });

  it("prunes events older than 90 days at most once per 6 h per isolate", async () => {
    d1.raw.prepare("INSERT INTO telemetry_events (ts, day, anon_id, campus, event, name) VALUES (0, '2026-01-01', 'a', 'goa', 'action', 'x')").run();
    await post("/t", { events: [ev()] });
    await Promise.all(waits);
    expect(rows("SELECT day FROM telemetry_events").map((r) => r.day)).toEqual(["2026-12-27"]);
    d1.raw.prepare("INSERT INTO telemetry_events (ts, day, anon_id, campus, event, name) VALUES (0, '2026-01-01', 'a', 'goa', 'action', 'x')").run();
    await post("/t", { events: [ev()] });
    await Promise.all(waits);
    expect(rows("SELECT COUNT(*) AS n FROM telemetry_events WHERE day = '2026-01-01'")[0].n).toBe(1);
  });

  it("forwards to PostHog US /batch/ via waitUntil, anonymous and person-less", async () => {
    env.POSTHOG_API_KEY = "phc_test";
    env.POSTHOG_HOST = "https://us.i.posthog.com/";
    await post("/t", { events: [ev({ props: { tab: "x", email: GOA } })], platform: "pwa" });
    await Promise.all(waits);
    expect(posthog).toHaveBeenCalledTimes(1);
    const [url, init] = posthog.mock.calls[0] as [string, RequestInit];
    expect(url).toBe("https://us.i.posthog.com/batch/");
    const sent = JSON.parse(init.body as string);
    expect(sent).toEqual({
      api_key: "phc_test",
      batch: [
        {
          event: "screen_view:home",
          distinct_id: await hmacHex("s3cret", "uid-1:2026-12-27"),
          timestamp: new Date(T0).toISOString(),
          properties: { tab: "x", campus: "goa", platform: "pwa", env: "prod", $process_person_profile: false },
        },
      ],
    });
    expect(init.body).not.toContain(GOA);
  });

  it("a PostHog failure never changes the answer; no key, no forwarding", async () => {
    env.POSTHOG_HOST = "https://us.i.posthog.com";
    expect((await post("/t", { events: [ev()] })).status).toBe(202);
    await Promise.all(waits);
    expect(posthog).not.toHaveBeenCalled();
    env.POSTHOG_API_KEY = "phc_test";
    posthog.mockRejectedValue(new Error("down"));
    expect((await post("/t", { events: [ev()] })).status).toBe(202);
    await Promise.all(waits);
    expect(posthog).toHaveBeenCalledTimes(1);
  });
});

describe("/learn/tags", () => {
  const tags = (list: object[], campus?: string) => post("/learn/tags", { tags: list, ...(campus ? { campus } : {}) });

  it("POST: auth, 503 unbound, cross-campus 403, bad input 400", async () => {
    expect((await post("/learn/tags", { tags: [] }, { Authorization: "" })).status).toBe(401);
    env.ANON_HMAC_SECRET = "";
    expect((await tags([{ course_id: "CS F111", tag: "CORE" }])).status).toBe(503);
    env.ANON_HMAC_SECRET = "s3cret";
    expect((await tags([{ course_id: "CS F111", tag: "CORE" }], "hyderabad")).status).toBe(403);
    expect((await tags([{ course_id: "CS F111", tag: "CORE" }], "mars")).status).toBe(400);
    expect((await tags([])).status).toBe(400);
    expect((await tags(Array.from({ length: 61 }, () => ({ course_id: "CS F111", tag: "CORE" })))).status).toBe(400);
    expect((await tags([{ course_id: "CS F111", tag: "ELECTIVE" }])).status).toBe(400);
    expect((await tags([{ course_id: "<script>", tag: "CORE" }])).status).toBe(400);
    expect(rows("SELECT * FROM learned_course_tags")).toEqual([]);
  });

  it("POST: one vote per person per course (a re-vote overwrites), no uid stored; GET aggregates", async () => {
    const r = await tags([{ course_id: " cs f111 ", tag: "CORE" }, { course_id: "HSS F222", tag: "HUEL" }]);
    expect(await r.json()).toEqual({ updated: 2 });
    await tags([{ course_id: "CS F111", tag: "DEL" }]); // same person changes their mind
    as(student("goa", 1), "uid-2");
    await tags([{ course_id: "CS F111", tag: "DEL" }]);
    const stored = rows("SELECT * FROM learned_course_tags");
    expect(stored).toHaveLength(3);
    expect(JSON.stringify(stored)).not.toContain("uid-");
    expect(stored.find((s) => s.course_id === "CS F111" && s.voter_hash === stored[0].voter_hash)!.tag).toBe("DEL");

    const g = await get("/learn/tags/goa");
    expect(g.status).toBe(200);
    expect(await g.json()).toEqual({
      campus: "goa",
      updatedAt: T0,
      courses: {
        "CS F111": { CORE: 0, DEL: 2, HUEL: 0, OPEL: 0, total: 2 },
        "HSS F222": { CORE: 0, DEL: 0, HUEL: 1, OPEL: 0, total: 1 },
      },
    });
  });

  it("an owner may vote on any campus", async () => {
    as(OWNER);
    expect((await tags([{ course_id: "CS F111", tag: "OPEL" }], "pilani")).status).toBe(200);
    expect((await tags([{ course_id: "CS F111", tag: "OPEL" }])).status).toBe(400); // no campus of their own
  });

  it("GET: 404 unknown campus, 401, cross-campus 403, 503 unbound", async () => {
    expect((await get("/learn/tags/mars")).status).toBe(404);
    as(HYD);
    expect((await get("/learn/tags/goa")).status).toBe(403);
    as(GOA);
    env.DB = undefined;
    expect((await get("/learn/tags/goa")).status).toBe(503);
  });

  it("GET: cached 6 h in the isolate and the hub's SQLite", async () => {
    await tags([{ course_id: "CS F111", tag: "CORE" }]);
    const first = await read(get("/learn/tags/goa"));
    expect(hubs.goa.putCached).toHaveBeenCalledWith("learn_tags:goa", "ttl", JSON.stringify(first));
    as(student("goa", 1), "uid-2");
    await tags([{ course_id: "CS F111", tag: "CORE" }]);
    expect(await read(get("/learn/tags/goa"))).toEqual(first); // isolate memo
    resetTelemetryCaches(); // new isolate: the hub answers
    expect(await read(get("/learn/tags/goa"))).toEqual(first);
    expect(hubs.goa.putCached).toHaveBeenCalledTimes(1);
    vi.setSystemTime(T0 + 6 * 3_600_000 + 1);
    const fresh = await read(get("/learn/tags/goa"));
    expect(fresh.courses["CS F111"].CORE).toBe(2);
  });
});

describe("GET /learn/defaults/<campus>", () => {
  const seed = (day: string, event: string, name: string, count: number, campus = "goa") =>
    d1.raw.prepare("INSERT INTO telemetry_daily (day, campus, event, name, count) VALUES (?, ?, ?, ?, ?)").run(day, campus, event, name, count);

  it("auth and campus gates", async () => {
    expect((await get("/learn/defaults/mars")).status).toBe(404);
    as(HYD);
    expect((await get("/learn/defaults/goa")).status).toBe(403);
  });

  it("computes the top screens and actions of the last 30 days, stores them, caches 24 h", async () => {
    seed("2026-12-20", "screen_view", "cgpa", 9);
    seed("2026-12-26", "screen_view", "home", 4);
    seed("2026-12-25", "screen_view", "home", 7);
    seed("2026-10-01", "screen_view", "old", 999); // over 30 days
    seed("2026-12-20", "screen_view", "theirs", 999, "pilani");
    seed("2026-12-20", "action", "cgpa.save", 3);
    for (let i = 0; i < 12; i++) seed("2026-12-21", "action", `a${String(i).padStart(2, "0")}`, 1);
    const body = await read(get("/learn/defaults/goa"));
    expect(body.screens).toEqual(["home", "cgpa"]);
    expect(body.actions).toHaveLength(10);
    expect(body.actions[0]).toBe("cgpa.save");
    expect(rows("SELECT campus, updated_at FROM cold_start_defaults")).toEqual([{ campus: "goa", updated_at: T0 }]);
    expect(hubs.goa.rows.get("learn_defaults:goa")!.body).toBe(JSON.stringify(body));

    seed("2026-12-27", "screen_view", "new", 1000);
    resetTelemetryCaches();
    expect((await read(get("/learn/defaults/goa"))).screens).toEqual(["home", "cgpa"]); // the hub, under 24 h
    resetTelemetryCaches();
    hubs.goa.rows.clear();
    expect((await read(get("/learn/defaults/goa"))).screens).toEqual(["home", "cgpa"]); // the stored row, under 24 h
    vi.setSystemTime(T0 + 24 * 3_600_000 + 1);
    expect((await read(get("/learn/defaults/goa"))).screens[0]).toBe("new");
  });
});

describe("GET /analytics/summary", () => {
  const seed = (day: string, campus: string, event: string, name: string, count: number) =>
    d1.raw.prepare("INSERT INTO telemetry_daily (day, campus, event, name, count) VALUES (?, ?, ?, ?, ?)").run(day, campus, event, name, count);

  beforeEach(() => {
    seed("2026-12-27", "goa", "screen_view", "home", 5);
    seed("2026-12-27", "hyderabad", "screen_view", "home", 2);
    seed("2026-12-26", "goa", "screen_view", "cgpa", 3);
    seed("2026-12-26", "goa", "action", "cgpa.save", 4);
    seed("2026-12-26", "goa", "funnel", "signup:done", 1);
    seed("2026-12-26", "goa", "error", "sync:timeout", 2);
    seed("2026-06-01", "goa", "screen_view", "ancient", 100);
  });

  it("403s a student, 401s no token, 503s unbound", async () => {
    expect((await get("/analytics/summary")).status).toBe(403);
    verify.mockRejectedValue(new Error("bad"));
    expect((await get("/analytics/summary")).status).toBe(401);
    as(OWNER);
    env.DB = undefined;
    expect((await get("/analytics/summary")).status).toBe(503);
  });

  it("an owner gets totals, tops, funnels, errors and the daily series", async () => {
    as(OWNER);
    const r = await get("/analytics/summary");
    expect(r.status).toBe(200);
    expect(await r.json()).toEqual({
      days: 30,
      campus: "all",
      totalsByEvent: { screen_view: 10, action: 4, funnel: 1, error: 2 },
      topScreens: [{ name: "home", count: 7 }, { name: "cgpa", count: 3 }],
      topActions: [{ name: "cgpa.save", count: 4 }],
      funnels: [{ name: "signup:done", count: 1 }],
      errors: [{ name: "sync:timeout", count: 2 }],
      dailySeries: [
        { day: "2026-12-26", total: 10, byEvent: { screen_view: 3, action: 4, funnel: 1, error: 2 } },
        { day: "2026-12-27", total: 7, byEvent: { screen_view: 7 } },
      ],
    });
  });

  it("clamps days to 1..90 and filters by campus; 400 on a bad campus", async () => {
    as(OWNER);
    const one = await read(get("/analytics/summary?days=0"));
    expect(one.days).toBe(1);
    expect(one.dailySeries.map((d: { day: string }) => d.day)).toEqual(["2026-12-27"]);
    expect((await read(get("/analytics/summary?days=500"))).days).toBe(90);
    expect((await read(get("/analytics/summary?days=junk"))).days).toBe(30);
    const hyd = await read(get("/analytics/summary?campus=hyderabad"));
    expect(hyd.campus).toBe("hyderabad");
    expect(hyd.totalsByEvent).toEqual({ screen_view: 2 });
    expect((await get("/analytics/summary?campus=mars")).status).toBe(400);
  });
});
