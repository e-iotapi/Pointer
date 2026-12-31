import { readFileSync } from "node:fs";
import { describe, it, expect, vi, beforeEach, afterEach } from "vitest";
import worker, { type LogEnv } from "../src/logs/index";
import { messageShape, stackFrames } from "../src/logs/shape";
import { fakeD1 } from "./d1";

// The same cases run against the app's copy of these two functions.
const cases: { messages: [string, string][]; stacks: [string, string][] } = JSON.parse(
  readFileSync(new URL("./fixtures/log_shape.json", import.meta.url), "utf8"),
);

const T0 = Date.UTC(2026, 11, 31, 6, 0);
const DAY = 86_400_000;
const ORIGIN = "https://pointer-bits-pilani.pages.dev";
const KEY = "read-key";
let d1: ReturnType<typeof fakeD1>;
let limit: ReturnType<typeof vi.fn>;
let env: LogEnv;

const valid = (over: object = {}) => ({
  code: "async_error", message: "FormatException: Invalid double", stack: "main.dart.js:133:19",
  route: "/more/reviews/id", channel: "stable", build: "0123456789ab", ...over,
});
const call = (method: string, path: string, body?: unknown, headers: Record<string, string> = {}) =>
  worker.fetch(new Request("https://logs.example" + path, { method, headers, body: typeof body === "string" ? body : JSON.stringify(body) }), env);
// As navigator.sendBeacon sends it: a string body is text/plain.
const send = (body: unknown, origin: string | null = ORIGIN) => call("POST", "/e", body, origin ? { Origin: origin } : {});
const admin = (method: string, path: string, body?: unknown, key = KEY) => call(method, path, body, { Authorization: `Bearer ${key}` });
const rows = (): any[] => d1.raw.prepare("SELECT * FROM error_groups ORDER BY first_seen").all().map((r) => ({ ...r }));

beforeEach(() => {
  vi.useFakeTimers({ toFake: ["Date"] });
  vi.setSystemTime(T0);
  d1 = fakeD1("logs_migrations");
  limit = vi.fn(async () => ({ success: true }));
  env = { LOG_DB: d1.db, ALLOWED_ORIGINS: ORIGIN, LOG_READ_KEY: KEY, INGEST_LIMIT: { limit } as unknown as RateLimit };
});
afterEach(() => void vi.useRealTimers());

describe("what may leave a device", () => {
  it.each(cases.messages)("message %j becomes %j", (raw, want) => expect(messageShape(raw)).toBe(want));
  it.each(cases.stacks)("stack %j becomes %j", (raw, want) => expect(stackFrames(raw)).toBe(want));

  it("no case lets the person or the mark through", () => {
    for (const [, want] of [...cases.messages, ...cases.stacks]) expect(want).not.toMatch(/Alice|\b91/);
  });

  it("shaping a shape changes nothing, so the client and the Worker agree", () => {
    for (const [, want] of cases.messages) expect(messageShape(want)).toBe(want);
    for (const [, want] of cases.stacks) expect(stackFrames(want)).toBe(want);
  });

  it("bounds both", () => {
    expect(messageShape("x".repeat(2000) + "Error").length).toBe(512);
    expect(messageShape(`type '${"x".repeat(2000)}' is not a subtype of type 'int'`)).toBe("Unknown");
    const long = Array.from({ length: 500 }, (_, i) => `at ${"f".repeat(80)}.js:${i}:123456`).join("\n");
    expect(stackFrames(long).split("\n").length).toBe(40);
    expect(stackFrames(long).length).toBeLessThanOrEqual(4096);
  });
});

describe("POST /e", () => {
  it("stores one group per error and counts repeats", async () => {
    const res = await send(valid());
    expect([res.status, await res.json()]).toEqual([202, { ok: true }]);
    vi.setSystemTime(T0 + 5000);
    await send(valid());
    await send(valid({ code: "flutter_error" }));
    expect(rows()).toHaveLength(2);
    expect(rows()[0]).toEqual({
      fingerprint: expect.stringMatching(/^[0-9a-f]{64}$/), code: "async_error", message_shape: "FormatException: Invalid double",
      stack_sample: "main.dart.js:133:19", route: "/more/reviews/id", channel: "stable", build: "0123456789ab",
      count: 2, first_seen: T0, last_seen: T0 + 5000, status: "open",
    });
  });

  it("keeps builds and channels apart: their line numbers mean different code", async () => {
    for (const over of [{}, { build: "ba9876543210" }, { channel: "beta" }]) await send(valid(over));
    expect(rows()).toHaveLength(3);
  });

  it("reopens a resolved group that comes back, and leaves an ignored one ignored", async () => {
    await send(valid());
    const set = (s: string) => d1.raw.prepare("UPDATE error_groups SET status = ?").run(s);
    set("resolved");
    await send(valid());
    expect(rows()[0].status).toBe("open");
    set("ignored");
    await send(valid());
    expect(rows()[0]).toMatchObject({ status: "ignored", count: 3 });
  });

  it("masks text a client failed to mask", async () => {
    await send(valid({ message: "FormatException: Invalid double\nAlice 91.5", stack: "Error: Alice 91\n at c (https://h/calculator/main.dart.js:1:2)" }));
    expect(JSON.stringify(rows())).not.toMatch(/Alice|91/);
    expect(rows()[0]).toMatchObject({ message_shape: "FormatException: Invalid double", stack_sample: "main.dart.js:1:2" });
  });

  it("needs no stack or route", async () => {
    const { stack: _s, route: _r, ...rest } = valid();
    expect((await send(rest)).status).toBe(202);
    expect(rows()[0]).toMatchObject({ stack_sample: null, route: null });
  });

  it.each(["uid", "email", "campus", "state", "anything"])("refuses a body with %s", async (k) => {
    expect((await send(valid({ [k]: "x" }))).status).toBe(400);
    expect(rows()).toEqual([]);
  });

  it.each([
    ["an unknown code", { code: "other" }], ["an unknown channel", { channel: "prod" }], ["a message that is not text", { message: 1 }],
    ["no message", { message: undefined }], ["a stack that is not text", { stack: {} }], ["a route with a query", { route: "/a?u=1" }],
    ["a route with an address", { route: "/a@b" }], ["a build with spaces", { build: "a b" }], ["a long route", { route: "/" + "a".repeat(128) }],
  ])("refuses %s", async (_n, over) => {
    expect((await send(valid(over))).status).toBe(400);
    expect(rows()).toEqual([]);
  });

  it("refuses a body that is not a JSON object", async () => {
    for (const b of ["{", "[]", "null", '"x"']) expect((await send(b)).status).toBe(400);
  });

  it("refuses more than 8 KB", async () => {
    expect((await send(valid({ stack: "x".repeat(8200) }))).status).toBe(413);
  });

  it("answers the app's origins only", async () => {
    for (const o of [null, "https://evil.example", ORIGIN + ".evil.example", "http://localhost.evil.example"]) expect((await send(valid(), o)).status).toBe(403);
    expect(rows()).toEqual([]);
    for (const o of ["http://localhost:5001", "http://127.0.0.1:5000"]) expect((await send(valid({ channel: "local" }), o)).status).toBe(202);
  });

  it("stops at the rate limit, under one key for everyone", async () => {
    limit.mockResolvedValueOnce({ success: false });
    expect((await send(valid())).status).toBe(429);
    expect(limit).toHaveBeenCalledWith({ key: "e" });
    expect(rows()).toEqual([]);
  });

  it("answers 503 when the database fails", async () => {
    d1.raw.exec("DROP TABLE error_groups");
    expect((await send(valid())).status).toBe(503);
    expect((await admin("GET", "/errors")).status).toBe(503);
  });

  it("still limits each instance when the binding is absent", async () => {
    delete env.INGEST_LIMIT;
    const codes = [];
    for (let i = 0; i < 11; i++) codes.push((await send(valid())).status);
    expect(codes).toEqual([...Array(10).fill(202), 429]);
    vi.setSystemTime(T0 + 60_000);
    expect((await send(valid())).status).toBe(202);
  });
});

describe("the owner's routes", () => {
  it("refuse without a key set, and without the right one", async () => {
    for (const [m, p] of [["GET", "/errors"], ["PATCH", "/errors/" + "a".repeat(64)]] as const) {
      const body = m === "PATCH" ? { status: "open" } : undefined;
      expect((await call(m, p, body)).status).toBe(401);
      expect((await admin(m, p, body, "wrong")).status).toBe(401);
      env.LOG_READ_KEY = "";
      expect((await admin(m, p, body)).status).toBe(503);
      expect((await call(m, p, body, { Authorization: "Bearer undefined" })).status).toBe(503);
      env.LOG_READ_KEY = KEY;
    }
  });

  it("GET /errors lists the newest first, filtered and bounded", async () => {
    await send(valid());
    vi.setSystemTime(T0 + 1000);
    await send(valid({ channel: "beta", build: "beta1" }));
    const list = async (q = "") => ((await (await admin("GET", "/errors" + q)).json()) as any).errors;
    expect((await list()).map((e: any) => e.channel)).toEqual(["beta", "stable"]);
    expect(await list("?channel=stable")).toHaveLength(1);
    expect(await list("?build=beta1&status=open")).toHaveLength(1);
    expect(await list("?status=resolved")).toEqual([]);
    expect(await list("?limit=1")).toHaveLength(1);
    for (const q of ["?limit=0", "?limit=101", "?limit=x", "?status=nope", "?channel=nope"]) expect((await admin("GET", "/errors" + q)).status).toBe(400);
  });

  it("GET /errors returns 50 unless asked, up to 100", async () => {
    for (let i = 0; i < 101; i++) await send(valid({ build: `b${i}` }));
    const n = async (q: string) => ((await (await admin("GET", "/errors" + q)).json()) as any).errors.length;
    expect([await n(""), await n("?limit=100")]).toEqual([50, 100]);
  });

  it("PATCH sets the status of one group", async () => {
    await send(valid());
    const path = "/errors/" + rows()[0].fingerprint;
    expect((await admin("PATCH", path, { status: "resolved" })).status).toBe(200);
    expect(rows()[0].status).toBe("resolved");
    for (const b of [{ status: "gone" }, {}, { status: "open", count: 0 }]) expect((await admin("PATCH", path, b)).status).toBe(400);
    expect((await admin("PATCH", "/errors/" + "a".repeat(64), { status: "open" })).status).toBe(404);
    expect((await admin("PATCH", "/errors/nope", { status: "open" })).status).toBe(404);
  });
});

it("GET /health answers without the database, anything else is 404", async () => {
  env.LOG_DB = undefined as unknown as D1Database;
  expect(await (await call("GET", "/health")).json()).toEqual({ ok: true });
  for (const [m, p] of [["GET", "/"], ["GET", "/e"], ["POST", "/errors"], ["OPTIONS", "/e"]]) expect((await call(m, p)).status).toBe(404);
});

it("the daily prune removes every group unseen for 30 days, whatever its status", async () => {
  const add = d1.raw.prepare("INSERT INTO error_groups (fingerprint, code, message_shape, channel, build, first_seen, last_seen, status) VALUES (?, 'async_error', 'x', 'beta', 'b', 0, ?, ?)");
  for (let i = 0; i < 1200; i++) add.run(`old${i}`, T0 - 30 * DAY - 1, ["open", "resolved", "ignored"][i % 3]);
  add.run("kept", T0 - 30 * DAY, "open");
  await worker.scheduled({} as ScheduledController, env);
  expect(rows().map((r) => r.fingerprint)).toEqual(["kept"]);
});
