import { readFileSync } from "node:fs";
import { describe, it, expect, vi, beforeEach, afterEach } from "vitest";
import worker from "../src/index";
import { consensusTag, hmacHex, istDay, resetTelemetryCaches, scrubProps } from "../src/telemetry";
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

  it("scrubProps keeps safe scalars only, uses null prototype, blocks PII/encoded @/proto keys, and caps at 512 bytes", () => {
    expect(Object.getPrototypeOf(scrubProps(null))).toBeNull();
    expect(scrubProps(null)).toEqual({});
    expect(scrubProps([1])).toEqual({});
    const clean = scrubProps({
      email: "x", user_uid: "u", displayName: "n", grade: "A", marks: 9, score: 1, idToken: "t", authKey: "a", secret: 1, password: 1,
      phone: "999", mobile_no: "888", roll: "2024", cgpa: 9.1, sgpa: 8.8, gpa: 9.0,
      ["__proto__"]: "pollute", constructor: "bad", prototype: "bad",
      ok: "fine", n: 3, b: true, z: null, inf: Infinity, obj: {}, arr: [],
      at: "a@b", encAt: "a%40b", fullAt: "a＠b", long: "x".repeat(121), "bad key": 1,
    });
    expect(Object.getPrototypeOf(clean)).toBeNull();
    expect(clean).toEqual({ ok: "fine", n: 3, b: true, z: null });
    expect("phone" in clean || "cgpa" in clean || "sgpa" in clean || "gpa" in clean || "roll" in clean || "mobile_no" in clean).toBe(false);
    expect(Object.prototype.hasOwnProperty.call(clean, "constructor")).toBe(false);
    expect(Object.prototype.hasOwnProperty.call(clean, "prototype")).toBe(false);
    expect(Object.prototype.hasOwnProperty.call(clean, "__proto__")).toBe(false);
    const big = Object.fromEntries(Array.from({ length: 20 }, (_, i) => [`k${String(i).padStart(2, "0")}`, "v".repeat(40)]));
    const out = scrubProps(big);
    expect(new TextEncoder().encode(JSON.stringify(out)).byteLength).toBeLessThanOrEqual(512);
    expect(Object.keys(out)).toEqual(Object.keys(big).slice(0, Object.keys(out).length)); // the trailing keys went
    expect(Object.keys(out).length).toBeGreaterThan(5);
  });

  it("consensusTag applies dynamic sqrt(N) and 95% Wilson bounds across N=20, 100, 400, 1200 and prefers recent window", () => {
    const counts = (CORE: number, DEL = 0, HUEL = 0, OPEL = 0) => ({ CORE, DEL, HUEL, OPEL, total: CORE + DEL + HUEL + OPEL });
    // N=20: known minVotes=5 (0.55), new minVotes=3 (0.43)
    expect(consensusTag(counts(4, 0), 20)).toBeNull();
    expect(consensusTag(counts(5, 0), 20)).toBe("CORE"); // Wilson lower ~0.5655 >= 0.55
    expect(consensusTag(counts(3, 0), 20, { isNewCourse: true })).toBe("CORE"); // Wilson lower ~0.4385 >= 0.43
    // N=100: known minVotes=10, new minVotes=6
    expect(consensusTag(counts(9, 0), 100)).toBeNull();
    expect(consensusTag(counts(9, 1), 100)).toBe("CORE"); // 9/10 Wilson lower ~0.5958 >= 0.55
    expect(consensusTag(counts(8, 2), 100)).toBeNull(); // 8/10 Wilson lower ~0.4902 < 0.55
    expect(consensusTag(counts(6, 0), 100, { isNewCourse: true })).toBe("CORE");
    expect(consensusTag(counts(5, 0), 100, { isNewCourse: true })).toBeNull();
    // N=400: known minVotes=20, new minVotes=12
    expect(consensusTag(counts(19, 0), 400)).toBeNull();
    expect(consensusTag(counts(17, 3), 400)).toBe("CORE"); // 17/20 lower ~0.6396 >= 0.55
    expect(consensusTag(counts(11, 0), 400, { isNewCourse: true })).toBeNull();
    expect(consensusTag(counts(10, 2), 400, { isNewCourse: true })).toBe("CORE");
    // N=1200: known minVotes=35, new minVotes=20
    expect(consensusTag(counts(34, 0), 1200)).toBeNull();
    expect(consensusTag(counts(30, 5), 1200)).toBe("CORE");
    expect(consensusTag(counts(19, 0), 1200, { isNewCourse: true })).toBeNull();
    expect(consensusTag(counts(15, 5), 1200, { isNewCourse: true })).toBe("CORE");
    // Recent window wins when recent.total >= minVotes; otherwise falls back to all-time
    expect(consensusTag({ ...counts(30, 0), recent: counts(0, 10, 0, 0) }, 100)).toBe("DEL");
    expect(consensusTag({ ...counts(30, 0), recent: counts(5, 5, 0, 0) }, 100)).toBeNull(); // recent split overrides stale all-time
    expect(consensusTag({ ...counts(30, 0), recent: counts(0, 4, 0, 0) }, 100)).toBe("CORE"); // recent < minVotes -> fallback all-time
    // Ties never return a winner
    expect(consensusTag(counts(100, 100), 100, { isNewCourse: true })).toBeNull();
  });
});

describe("migrations", () => {
  const indexes = () => rows("SELECT name FROM sqlite_master WHERE type = 'index' AND tbl_name = 'telemetry_events' ORDER BY name").map((r) => r.name);

  it("leave telemetry_events with its day index only, and can run again", () => {
    expect(indexes()).toEqual(["idx_te_day"]);
    d1.raw.exec(readFileSync(new URL("../migrations/0003_drop_idx_te_name.sql", import.meta.url), "utf8"));
    expect(indexes()).toEqual(["idx_te_day"]);
  });

  it("the event queries still search by day, not the whole table", () => {
    for (const where of ["day < '2026-01-01'", "day >= '2026-01-01' AND campus = 'goa'"]) {
      const plan = rows(`EXPLAIN QUERY PLAN SELECT anon_id FROM telemetry_events WHERE ${where}`).map((r) => r.detail).join();
      expect(plan).toContain("idx_te_day");
    }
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

  it("forwards to PostHog US /batch/ via waitUntil, strips spoofed metadata, cancels body, anonymous and person-less", async () => {
    env.POSTHOG_API_KEY = "phc_test";
    env.POSTHOG_HOST = "https://us.i.posthog.com/";
    const cancel = vi.fn(async () => {});
    posthog.mockResolvedValueOnce({ body: { cancel } } as unknown as Response);
    await post("/t", {
      events: [
        ev({
          props: {
            tab: "x",
            email: GOA,
            batch: "1999",
            prog: "SPOOF",
            app_channel: "staging",
            platform: "evil",
            campus: "mars",
            env: "staging",
            $process_person_profile: true,
          },
        }),
      ],
      platform: "pwa",
    });
    await Promise.all(waits);
    expect(posthog).toHaveBeenCalledTimes(1);
    expect(cancel).toHaveBeenCalledTimes(1);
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
    expect(init.body).not.toContain("SPOOF");
    expect(init.body).not.toContain("1999");
  });

  it("429 past 120 requests per caller per IST day, before storing anything; other callers are not limited", async () => {
    for (let i = 0; i < 120; i++) expect((await post("/t", { events: [ev()] })).status).toBe(202);
    const r = await post("/t", { events: [ev()] });
    expect(r.status).toBe(429);
    expect(await r.json()).toEqual({ error: "rate limited" });
    expect(rows("SELECT COUNT(*) AS n FROM telemetry_events")[0].n).toBe(120);
    as(GOA, "uid-2");
    expect((await post("/t", { events: [ev()] })).status).toBe(202);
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
  const tags = (list: object[], campus?: string, prog?: string) =>
    post("/learn/tags", { tags: list, ...(campus ? { campus } : {}), ...(prog !== undefined ? { prog } : {}) });

  it("POST: auth, 503 unbound, cross-campus 403, bad input 400", async () => {
    expect((await post("/learn/tags", { tags: [] }, { Authorization: "" })).status).toBe(401);
    env.ANON_HMAC_SECRET = "";
    expect((await tags([{ course_id: "CS F111", tag: "CORE" }])).status).toBe(503);
    env.ANON_HMAC_SECRET = "s3cret";
    expect((await tags([{ course_id: "CS F111", tag: "CORE" }], "hyderabad")).status).toBe(403);
    expect((await tags([{ course_id: "CS F111", tag: "CORE" }], "mars")).status).toBe(400);
    expect((await tags([{ course_id: "CS F111", tag: "CORE" }], undefined, "bad!")).status).toBe(400);
    expect((await tags([{ course_id: "CS F111", tag: "CORE", prog: "1A" }])).status).toBe(400);
    expect((await tags([{ course_id: "CS F111", tag: "CORE" }], undefined, "Z9")).status).toBe(400); // well formed, not a BITS programme
    expect((await tags([{ course_id: "CS F111", tag: "CORE", prog: "A6" }])).status).toBe(400);
    expect((await tags([])).status).toBe(400);
    expect((await tags(Array.from({ length: 61 }, () => ({ course_id: "CS F111", tag: "CORE" })))).status).toBe(400);
    expect((await tags([{ course_id: "CS F111", tag: "ELECTIVE" }])).status).toBe(400);
    expect((await tags([{ course_id: "<script>", tag: "CORE" }])).status).toBe(400);
    expect(rows("SELECT * FROM learned_course_tags")).toEqual([]);
  });

  it("POST: one vote per person per course per degree (all 4 tags incl. HUEL), no uid stored; GET aggregates all-time + 180d recent + cohortSize", async () => {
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
      prog: null,
      cohortSize: 3, // 3 distinct voter_hash rows in learned_course_tags (2 for CS F111, 1 for HSS F222)
      updatedAt: T0,
      courses: {
        "CS F111": {
          CORE: 0, DEL: 2, HUEL: 0, OPEL: 0, total: 2,
          recent: { CORE: 0, DEL: 2, HUEL: 0, OPEL: 0, total: 2 },
        },
        "HSS F222": {
          CORE: 0, DEL: 0, HUEL: 1, OPEL: 0, total: 1,
          recent: { CORE: 0, DEL: 0, HUEL: 1, OPEL: 0, total: 1 },
        },
      },
    });
  });

  it("per-degree prog separates votes (including HUEL), computes prog cohortSize and 180d recent window, and 400s bad ?prog=", async () => {
    expect((await get("/learn/tags/goa?prog=a7")).status).toBe(400);
    expect((await get("/learn/tags/goa?prog=")).status).toBe(400);
    expect((await get("/learn/tags/goa?prog=123")).status).toBe(400);
    expect((await get("/learn/tags/goa?prog=Z9")).status).toBe(400);

    // Same user votes HUEL for A7 and OPEL for B3 (via per-item + top-level prog)
    await tags([{ course_id: "HSS F222", tag: "HUEL", prog: "a7" }, { course_id: "MATH F111", tag: "OPEL" }], undefined, "b3");
    // Second voter votes CORE for A7
    as(student("goa", 1), "uid-2");
    await tags([{ course_id: "CS F211", tag: "CORE" }], undefined, "A7");
    // Seed an old vote (> 180d ago) for A7 and 3 distinct telemetry_events anon_ids for A7
    const oldTs = T0 - 181 * 86_400_000;
    d1.raw
      .prepare("INSERT INTO learned_course_tags (voter_hash, campus, prog, course_id, tag, updated_at) VALUES (?, 'goa', 'A7', 'HSS F222', 'OPEL', ?)")
      .run("old-voter-1", oldTs);
    for (let i = 0; i < 3; i++) {
      d1.raw
        .prepare("INSERT INTO telemetry_events (ts, day, anon_id, campus, prog, event, name) VALUES (?, '2026-12-27', ?, 'goa', 'A7', 'screen_view', 'home')")
        .run(T0, `anon-a7-${i}`);
    }
    // 2 more anon_ids the day before: anon_id rotates daily, so these are user-days, not extra users
    for (let i = 0; i < 2; i++) {
      d1.raw
        .prepare("INSERT INTO telemetry_events (ts, day, anon_id, campus, prog, event, name) VALUES (?, '2026-12-26', ?, 'goa', 'A7', 'screen_view', 'home')")
        .run(T0 - 86_400_000, `anon-a7-prev-${i}`);
    }
    d1.raw
      .prepare("INSERT INTO telemetry_events (ts, day, anon_id, campus, prog, event, name) VALUES (?, '2026-12-27', 'anon-b3-0', 'goa', 'B3', 'screen_view', 'home')")
      .run(T0);

    const a7 = await read(get("/learn/tags/goa?prog=A7"));
    expect(a7).toEqual({
      campus: "goa",
      prog: "A7",
      cohortSize: 3, // max(peak daily anon_ids 3, not the 5 summed over days; 2 recent voters)
      updatedAt: T0,
      courses: {
        "CS F211": { CORE: 1, DEL: 0, HUEL: 0, OPEL: 0, total: 1, recent: { CORE: 1, DEL: 0, HUEL: 0, OPEL: 0, total: 1 } },
        "HSS F222": { CORE: 0, DEL: 0, HUEL: 1, OPEL: 1, total: 2, recent: { CORE: 0, DEL: 0, HUEL: 1, OPEL: 0, total: 1 } },
      },
    });
    const b3 = await read(get("/learn/tags/goa?prog=B3"));
    expect(b3).toEqual({
      campus: "goa",
      prog: "B3",
      cohortSize: 1,
      updatedAt: T0,
      courses: {
        "MATH F111": { CORE: 0, DEL: 0, HUEL: 0, OPEL: 1, total: 1, recent: { CORE: 0, DEL: 0, HUEL: 0, OPEL: 1, total: 1 } },
      },
    });
  });

  it("a re-vote under another prog overwrites the one row: one vote per person per course per campus", async () => {
    await tags([{ course_id: "HSS F222", tag: "HUEL" }], undefined, "A7");
    await tags([{ course_id: "HSS F222", tag: "OPEL" }], undefined, "B3");
    await tags([{ course_id: "HSS F222", tag: "CORE" }, { course_id: "HSS F222", tag: "DEL", prog: "A1" }]);
    expect(rows("SELECT voter_hash, prog, tag FROM learned_course_tags")).toEqual([
      { voter_hash: await hmacHex("s3cret", "uid-1:goa:HSS F222"), prog: "A1", tag: "DEL" },
    ]);
    const all = await read(get("/learn/tags/goa"));
    expect(all.courses["HSS F222"].total).toBe(1);
    expect(all.cohortSize).toBe(1);
  });

  it("POST: 429 past 40 requests per caller per IST day; other callers and the next day are not limited", async () => {
    for (let i = 0; i < 40; i++) expect((await tags([{ course_id: "CS F111", tag: "CORE" }])).status).toBe(200);
    const r = await tags([{ course_id: "CS F111", tag: "CORE" }]);
    expect(r.status).toBe(429);
    expect(await r.json()).toEqual({ error: "rate limited" });
    as(student("goa", 1), "uid-2");
    expect((await tags([{ course_id: "CS F111", tag: "CORE" }])).status).toBe(200);
    as(GOA);
    vi.setSystemTime(T0 + 86_400_000);
    expect((await tags([{ course_id: "CS F111", tag: "CORE" }])).status).toBe(200);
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

  it("GET: cached 6 h in the isolate and the hub's SQLite per prog key", async () => {
    await tags([{ course_id: "CS F111", tag: "CORE" }]);
    const first = await read(get("/learn/tags/goa"));
    expect(hubs.goa.putCached).toHaveBeenCalledWith("learn_tags:goa:all", "ttl", JSON.stringify(first));
    const a7 = await read(get("/learn/tags/goa?prog=A7"));
    expect(hubs.goa.putCached).toHaveBeenCalledWith("learn_tags:goa:A7", "ttl", JSON.stringify(a7));
    as(student("goa", 1), "uid-2");
    await tags([{ course_id: "CS F111", tag: "CORE" }]);
    expect(await read(get("/learn/tags/goa"))).toEqual(first); // isolate memo
    resetTelemetryCaches(); // new isolate: the hub answers
    expect(await read(get("/learn/tags/goa"))).toEqual(first);
    expect(hubs.goa.putCached).toHaveBeenCalledTimes(2);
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

  it("preserves the D1 row updated_at timestamp in ttlMemo and hub cache so staleness never doubles", async () => {
    const rowAt = T0 - 23 * 3_600_000;
    const oldPayload = JSON.stringify({ campus: "goa", updatedAt: rowAt, screens: ["old"], actions: [] });
    d1.raw.prepare("INSERT INTO cold_start_defaults (campus, payload, updated_at) VALUES ('goa', ?, ?)").run(oldPayload, rowAt);
    seed("2026-12-27", "screen_view", "fresh", 5);

    expect((await read(get("/learn/defaults/goa"))).screens).toEqual(["old"]);
    expect(hubs.goa.rows.get("learn_defaults:goa")!.updatedAt).toBe(rowAt);

    // 2 hours later (25 h after real row write), both isolate memo and hub cache expire
    vi.setSystemTime(T0 + 2 * 3_600_000);
    expect((await read(get("/learn/defaults/goa"))).screens).toEqual(["fresh"]);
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
    expect((await read(get("/analytics/summary?days="))).days).toBe(30);
    expect((await read(get("/analytics/summary?days=%20"))).days).toBe(30);
    const hyd = await read(get("/analytics/summary?campus=hyderabad"));
    expect(hyd.campus).toBe("hyderabad");
    expect(hyd.totalsByEvent).toEqual({ screen_view: 2 });
    expect((await get("/analytics/summary?campus=mars")).status).toBe(400);
  });
});
