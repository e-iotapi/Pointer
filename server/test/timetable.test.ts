import { describe, it, expect, vi, beforeEach, afterEach } from "vitest";
import worker, { builtMemo, headMemo, missMemo } from "../src/index";
import { readDoc } from "../src/firestore";
import { esc, fold } from "../src/timetable";
import { fakeHub } from "./d1";

vi.mock("../src/firestore", () => ({ readDoc: vi.fn() }));

const env = { PROJECT_ID: "p", FIREBASE_SA: "{}" } as any;
const store = new Map<string, Response>();
const ctx = { waitUntil: (p: Promise<unknown>) => void p.catch(() => {}) } as unknown as ExecutionContext;
const call = (path: string, init?: RequestInit) => worker.fetch(new Request("https://w.example" + path, init), env, ctx);

// Invented data only.
const docs: Record<string, any> = {
  "heads/goa": { v: { timetable: 7 } },
  "timetable/goa|current": { sem: "2026-1", marker: 3 },
  "timetable/goa|2026-1": {
    sem: "2026-1", campus: "goa", chunks: 2, marker: 3, publishedAt: "2026-09-01T00:00:00Z",
    hours: { "1": [480, 540] }, examSlots: { FN: [570, 750] },
    events: [
      { from: "2026-08-03", title: "Instruction begins", kind: "term" },
      { from: "2026-09-05", to: "2026-09-06", title: "Break, with; odd\\chars", kind: "holiday" },
    ],
  },
  "timetable/goa|2026-1|0": { n: 0, courses: { "AAA F111": { t: "Intro, Widgets", sec: [], mid: { d: "2026-10-12", s: 570, e: 660 }, compre: { d: "2026-12-10", slot: "FN", s: 570, e: 750 } } } },
  "timetable/goa|2026-1|1": { n: 1, courses: { "BBB F211": { t: "Gadgets", sec: [] } } },
};

beforeEach(() => {
  store.clear();
  builtMemo.clear();
  headMemo.clear();
  missMemo.clear();
  vi.mocked(readDoc).mockReset();
  vi.mocked(readDoc).mockImplementation(async (p: string) => docs[p] ?? null);
  vi.stubGlobal("caches", {
    default: {
      match: async (r: Request) => store.get(r.url)?.clone(),
      put: async (r: Request, res: Response) => void store.set(r.url, res.clone()),
    },
  });
});

describe("GET /timetable/:campus.json", () => {
  it("merges meta and chunks, with the contract headers", async () => {
    const r = await call("/timetable/goa.json");
    expect(r.status).toBe(200);
    expect(r.headers.get("Cache-Control")).toBe("public, max-age=300");
    expect(r.headers.get("ETag")).toBe('"3"');
    expect(r.headers.get("X-Pointer-Marker")).toBe("3");
    const j: any = await r.json();
    expect(j).toMatchObject({ v: 1, campus: "goa", sem: "2026-1", marker: 3, publishedAt: Date.parse("2026-09-01T00:00:00Z") });
    expect(Object.keys(j.courses)).toEqual(["AAA F111", "BBB F211"]);
    expect(j.events).toHaveLength(2);
  });

  it("an edge copy names its own marker, or none if it was saved before there was a header", async () => {
    await call("/timetable/goa.json");
    builtMemo.clear();
    expect((await call("/timetable/goa.json")).headers.get("X-Pointer-Marker")).toBe("3");
    builtMemo.clear();
    const url = "https://w.example/timetable/goa.json";
    store.set(url, new Response(await store.get(url)!.text(), { headers: { "content-type": "application/json", etag: '"3"' } }));
    expect((await call("/timetable/goa.json")).headers.get("X-Pointer-Marker")).toBeNull();
    // The calendar file is for calendar apps, which know no markers.
    expect((await call("/calendar/goa.ics")).headers.get("X-Pointer-Marker")).toBeNull();
  });

  it("answers 304 to a matching ETag and reads Firestore once", async () => {
    await call("/timetable/goa.json");
    const n = vi.mocked(readDoc).mock.calls.length;
    expect(n).toBe(5); // heads, current, meta, 2 chunks
    const r = await call("/timetable/goa.json", { headers: { "If-None-Match": '"3"' } });
    expect(r.status).toBe(304);
    expect(vi.mocked(readDoc).mock.calls.length).toBe(n);
  });

  it("serves from the edge copy when the isolate memo is cold", async () => {
    await call("/timetable/goa.json");
    await new Promise((r) => setTimeout(r, 0));
    builtMemo.clear();
    vi.mocked(readDoc).mockClear();
    expect(((await (await call("/timetable/goa.json")).json()) as any).marker).toBe(3);
    expect(readDoc).not.toHaveBeenCalled();
  });

  it("rebuilds without reading timetable docs while the counter is unchanged; a moved counter rebuilds", async () => {
    const tt = () => vi.mocked(readDoc).mock.calls.filter((c) => String(c[0]).startsWith("timetable/")).length;
    await call("/timetable/goa.json");
    await new Promise((r) => setTimeout(r, 0));
    expect(tt()).toBe(4);
    expect([...store.keys()]).toContain("https://w.example/timetable/goa.json?m=7");
    // the isolate memo and the short edge key are gone, the counter has not moved
    builtMemo.clear();
    headMemo.clear();
    store.delete("https://w.example/timetable/goa.json");
    vi.mocked(readDoc).mockClear();
    const r = await call("/timetable/goa.json");
    expect(((await r.json()) as any).marker).toBe(3);
    expect(r.headers.get("Cache-Control")).toBe("public, max-age=300");
    expect(tt()).toBe(0);
    // the counter moves: the build runs again
    builtMemo.clear();
    headMemo.clear();
    store.delete("https://w.example/timetable/goa.json");
    store.delete("https://w.example/heads/goa");
    docs["heads/goa"] = { v: { timetable: 8 } };
    await call("/timetable/goa.json");
    expect(tt()).toBe(4);
    docs["heads/goa"] = { v: { timetable: 7 } };
  });

  it("404 {error} when nothing is published, and keeps it out of the edge cache", async () => {
    vi.mocked(readDoc).mockResolvedValue(null);
    const r = await call("/timetable/goa.json");
    expect(r.status).toBe(404);
    expect(await r.json()).toEqual({ error: "not published" });
    await new Promise((r) => setTimeout(r, 0));
    expect([...store.keys()].filter((k) => k.includes("/timetable/"))).toEqual([]);
    expect((await call("/timetable/mars.json")).status).toBe(404);
  });

  it("502 on a Firestore error", async () => {
    vi.mocked(readDoc).mockRejectedValue(new Error("boom"));
    expect((await call("/timetable/goa.json")).status).toBe(502);
  });
});

describe("GET /calendar/:campus.ics", () => {
  it("is RFC 5545 with academic events and every exam, CRLF throughout", async () => {
    const r = await call("/calendar/goa.ics");
    expect(r.status).toBe(200);
    expect(r.headers.get("Content-Type")).toBe("text/calendar; charset=utf-8");
    expect(r.headers.get("Cache-Control")).toBe("public, max-age=3600");
    const t = await r.text();
    expect(t.startsWith("BEGIN:VCALENDAR\r\n")).toBe(true);
    expect(t.endsWith("END:VCALENDAR\r\n")).toBe(true);
    expect(t.replace(/\r\n/g, "")).not.toMatch(/[\r\n]/);
    for (const l of t.split("\r\n")) expect(new TextEncoder().encode(l).length).toBeLessThanOrEqual(75);
    expect(t).toContain("PRODID:-//Pointer//Campus Calendar//EN");
    expect(t).toContain("X-WR-CALNAME:Goa academic calendar 2026-1");
    expect(t).toContain("REFRESH-INTERVAL;VALUE=DURATION:P1D");
    expect(t).toContain("BEGIN:VTIMEZONE\r\nTZID:Asia/Kolkata");
    // one-day event: DTEND exclusive next day; multi-day: to + 1
    expect(t).toContain("DTSTART;VALUE=DATE:20260803\r\nDTEND;VALUE=DATE:20260804");
    expect(t).toContain("DTSTART;VALUE=DATE:20260905\r\nDTEND;VALUE=DATE:20260907");
    expect(t).toContain("SUMMARY:Break\\, with\\; odd\\\\chars");
    expect(t).toContain("CATEGORIES:holiday");
    expect(t).toContain("DTSTART;TZID=Asia/Kolkata:20261012T093000\r\nDTEND;TZID=Asia/Kolkata:20261012T110000");
    expect(t).toContain("SUMMARY:AAA F111 Midsem\r\nDESCRIPTION:Intro\\, Widgets");
    expect(t).toContain("SUMMARY:AAA F111 Compre");
    expect(t).toContain("DTSTART;TZID=Asia/Kolkata:20261210T093000\r\nDTEND;TZID=Asia/Kolkata:20261210T123000");
    expect(t).not.toContain("BBB F211 Midsem");
    expect(t).toContain("DTSTAMP:20260901T000000Z");
    expect(t).toMatch(/UID:goa-2026-1-[0-9a-f]{40}@pointer/);
    expect(t).toContain("UID:goa-2026-1-AAA-F111-mid@pointer");
  });

  it("UIDs are stable across calls", async () => {
    const a = await (await call("/calendar/goa.ics")).text();
    builtMemo.clear();
    store.clear();
    const b = await (await call("/calendar/goa.ics")).text();
    expect(a).toBe(b);
  });

  it("404 when nothing is published", async () => {
    vi.mocked(readDoc).mockResolvedValue(null);
    expect((await call("/calendar/goa.ics")).status).toBe(404);
  });
});

describe("not published (tt404:<campus>)", () => {
  const T0 = 1_000_000;
  let hub: ReturnType<typeof fakeHub>;
  let head: Record<string, unknown>;
  let published: boolean;
  const hubEnv = () => ({ ...env, HUB: { idFromName: (n: string) => n, get: () => hub } });
  const get = (path: string, e: any = hubEnv()) => worker.fetch(new Request("https://w.example" + path), e, ctx);
  const ttReads = () => vi.mocked(readDoc).mock.calls.filter(([p]) => p.startsWith("timetable/")).length;
  const newIsolate = () => {
    headMemo.clear();
    missMemo.clear();
    builtMemo.clear();
  };

  beforeEach(() => {
    vi.useFakeTimers();
    vi.setSystemTime(T0);
    hub = fakeHub();
    head = {};
    published = false;
    vi.stubGlobal("caches", { default: { match: async () => undefined, put: async () => {} } }); // workers.dev
    vi.mocked(readDoc).mockImplementation(async (p: string) => (p.startsWith("heads/") ? head : published ? docs[p] ?? null : null));
  });
  afterEach(() => vi.useRealTimers());

  it("is remembered 5 min in the isolate, for the timetable and the calendar alike", async () => {
    const a = await get("/timetable/goa.json");
    expect(a.status).toBe(404);
    expect(ttReads()).toBe(1);
    const b = await get("/calendar/goa.ics");
    expect(b.status).toBe(404);
    expect(await b.json()).toEqual({ error: "not published" });
    vi.setSystemTime(T0 + 299_999);
    expect((await get("/timetable/goa.json")).status).toBe(404);
    expect(ttReads()).toBe(1);
    vi.setSystemTime(T0 + 300_000);
    expect((await get("/timetable/goa.json")).status).toBe(404);
    expect(ttReads()).toBe(2);
  });

  it("is remembered in the hub under its first age, so a new isolate reads nothing and does not extend it", async () => {
    await get("/timetable/goa.json");
    expect(hub.rows.get("tt404:goa")).toEqual({ marker: "none", body: '{"error":"not published"}', updatedAt: T0 });
    vi.setSystemTime(T0 + 200_000);
    newIsolate();
    expect((await get("/calendar/goa.ics")).status).toBe(404);
    expect(ttReads()).toBe(1);
    vi.setSystemTime(T0 + 300_000);
    expect((await get("/calendar/goa.ics")).status).toBe(404);
    expect(ttReads()).toBe(2);
  });

  it("ends early when the head's timetable counter moves: a first publish is not hidden for 5 min", async () => {
    await get("/timetable/goa.json");
    published = true;
    head = { v: { timetable: 1 } };
    vi.setSystemTime(T0 + 60_000); // the head copies have aged out, the 404 has not
    expect((await get("/timetable/goa.json")).status).toBe(200);
    expect((await get("/calendar/goa.ics")).status).toBe(200);
  });

  it("is per campus, and a Firestore error is never remembered as a 404", async () => {
    await get("/timetable/goa.json");
    await get("/timetable/pilani.json");
    expect([...hub.rows.keys()].filter((k) => k.startsWith("tt404:"))).toEqual(["tt404:goa", "tt404:pilani"]);
    vi.mocked(readDoc).mockRejectedValue(new Error("boom"));
    expect((await get("/timetable/hyderabad.json")).status).toBe(502);
    expect(hub.rows.has("tt404:hyderabad")).toBe(false);
  });

  it("a hub that fails only costs the read", async () => {
    hub.getCached.mockRejectedValue(new Error("down"));
    hub.putCached.mockRejectedValue(new Error("down"));
    expect((await get("/timetable/goa.json")).status).toBe(404);
    published = true;
    newIsolate();
    expect((await get("/timetable/goa.json")).status).toBe(200);
  });
});

describe("ics helpers", () => {
  it("escapes", () => expect(esc("a,b;c\\d\ne")).toBe("a\\,b\\;c\\\\d\\ne"));
  it("folds by octets without splitting a character", () => {
    const line = "SUMMARY:" + "é".repeat(60);
    const f = fold(line);
    const parts = f.split("\r\n");
    expect(parts.length).toBeGreaterThan(1);
    for (const p of parts) expect(new TextEncoder().encode(p).length).toBeLessThanOrEqual(75);
    expect(parts.slice(1).every((p) => p.startsWith(" "))).toBe(true);
    expect(parts.map((p, i) => (i ? p.slice(1) : p)).join("")).toBe(line);
  });
});
