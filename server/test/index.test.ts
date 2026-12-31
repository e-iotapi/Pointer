import { describe, it, expect, vi, beforeEach, afterEach } from "vitest";
import worker, { headMemo } from "../src/index";
import { readDoc } from "../src/firestore";
import { fakeHub } from "./d1";
import { student } from "./accounts";

vi.mock("../src/firestore", () => ({ readDoc: vi.fn() }));
const verify = vi.hoisted(() => vi.fn());
vi.mock("../src/token", () => ({ verifyIdToken: verify }));

const env = { PROJECT_ID: "p", FIREBASE_SA: "{}", ALLOWED_ORIGINS: "https://a.example,https://b.example" } as any;
const store = new Map<string, Response>();
const ctx = { waitUntil: (p: Promise<unknown>) => void p.catch(() => {}) } as unknown as ExecutionContext;
const call = (path: string, init?: RequestInit) =>
  worker.fetch(new Request("https://w.example" + path, init), env, ctx);

beforeEach(() => {
  store.clear();
  headMemo.clear();
  vi.mocked(readDoc).mockReset();
  vi.stubGlobal("caches", {
    default: {
      match: async (r: Request) => store.get(r.url)?.clone(),
      put: async (r: Request, res: Response) => void store.set(r.url, res.clone()),
    },
  });
});

describe("GET /heads/:campus", () => {
  it("404s on an unknown campus", async () => {
    expect((await call("/heads/mars")).status).toBe(404);
    expect(readDoc).not.toHaveBeenCalled();
  });

  it("reads once, then serves from the cache", async () => {
    vi.mocked(readDoc).mockResolvedValue({ goa: 3 });
    const a = await call("/heads/goa");
    expect(a.status).toBe(200);
    expect(a.headers.get("Cache-Control")).toBe("max-age=0");
    await new Promise((r) => setTimeout(r, 0));
    expect(store.get("https://w.example/heads/goa")!.headers.get("Cache-Control")).toBe("public, max-age=60");
    expect(await a.json()).toEqual({ goa: 3 });
    await new Promise((r) => setTimeout(r, 0));
    const b = await call("/heads/goa");
    expect(await b.json()).toEqual({ goa: 3 });
    expect(readDoc).toHaveBeenCalledTimes(1);
    expect(readDoc).toHaveBeenCalledWith("heads/goa", env);
  });

  it("with no working edge cache, reads once a minute per campus", async () => {
    vi.mocked(readDoc).mockResolvedValue({ goa: 3 });
    vi.stubGlobal("caches", { default: { match: async () => undefined, put: async () => {} } });
    for (let i = 0; i < 5; i++) expect(await (await call("/heads/goa")).json()).toEqual({ goa: 3 });
    expect(readDoc).toHaveBeenCalledTimes(1);
    headMemo.get("goa")!.at -= 61_000;
    await call("/heads/goa");
    expect(readDoc).toHaveBeenCalledTimes(2);
  });

  it("answers {} for a missing doc", async () => {
    vi.mocked(readDoc).mockResolvedValue(null);
    expect(await (await call("/heads/pilani")).json()).toEqual({});
  });

  it("404s on dubai (removed, 8b-3)", async () => {
    expect((await call("/heads/dubai")).status).toBe(404);
  });

  it("502s on a Firestore error and does not cache", async () => {
    vi.mocked(readDoc).mockRejectedValue(new Error("boom"));
    expect((await call("/heads/pilani")).status).toBe(502);
    await new Promise((r) => setTimeout(r, 0));
    expect(store.size).toBe(0);
  });

  it("echoes an allowed origin only", async () => {
    vi.mocked(readDoc).mockResolvedValue({});
    const ok = await call("/heads/goa", { headers: { Origin: "https://b.example" } });
    expect(ok.headers.get("Access-Control-Allow-Origin")).toBe("https://b.example");
    store.clear();
    const bad = await call("/heads/goa", { headers: { Origin: "https://evil.example" } });
    expect(bad.headers.get("Access-Control-Allow-Origin")).toBeNull();
    expect(bad.headers.get("Vary")).toContain("Origin");
  });

  it("does not leak one origin's CORS header to another via the cache", async () => {
    vi.mocked(readDoc).mockResolvedValue({});
    await call("/heads/goa", { headers: { Origin: "https://a.example" } });
    await new Promise((r) => setTimeout(r, 0));
    const b = await call("/heads/goa", { headers: { Origin: "https://b.example" } });
    expect(b.headers.get("Access-Control-Allow-Origin")).toBe("https://b.example");
  });

  it("lets the browser keep a preflight's answer for a day, for our own origins only", async () => {
    const ask = (method: string, origin: string) => call("/shared/notices/goa", { method, headers: { Origin: origin } });
    expect((await ask("OPTIONS", "https://a.example")).headers.get("Access-Control-Max-Age")).toBe("86400");
    expect((await ask("OPTIONS", "https://other.example")).headers.get("Access-Control-Max-Age")).toBeNull();
    expect((await ask("GET", "https://a.example")).headers.get("Access-Control-Max-Age")).toBeNull();
  });

  it("answers OPTIONS with 204", async () => {
    const r = await call("/heads/goa", { method: "OPTIONS", headers: { Origin: "https://a.example" } });
    expect(r.status).toBe(204);
    expect(r.headers.get("Access-Control-Allow-Origin")).toBe("https://a.example");
  });
});

describe("GET /heads/:campus through the hub's saved copy (head:<campus>)", () => {
  const T0 = 1_000_000;
  let hub: ReturnType<typeof fakeHub>;
  const get = () => {
    const hubEnv = { ...env, HUB: { idFromName: (n: string) => n, get: () => hub } } as any;
    return worker.fetch(new Request("https://w.example/heads/goa"), hubEnv, ctx);
  };
  beforeEach(() => {
    vi.useFakeTimers();
    vi.setSystemTime(T0);
    hub = fakeHub();
    vi.stubGlobal("caches", { default: { match: async () => undefined, put: async () => {} } }); // workers.dev
    vi.mocked(readDoc).mockResolvedValue({ catalog: 3, v: { p: 1 } });
  });
  afterEach(() => vi.useRealTimers());

  it("a new isolate reuses it under 60 s from the read, then reads again", async () => {
    await get();
    expect(hub.rows.get("head:goa")).toEqual({ marker: "ttl", body: '{"catalog":3,"v":{"p":1}}', updatedAt: T0 });
    vi.setSystemTime(T0 + 59_999);
    headMemo.clear();
    expect(await (await get()).json()).toEqual({ catalog: 3, v: { p: 1 } });
    expect(readDoc).toHaveBeenCalledTimes(1);
    vi.setSystemTime(T0 + 60_000); // the isolate's memo took the row's age, not a new minute
    await get();
    expect(readDoc).toHaveBeenCalledTimes(2);
    expect(hub.rows.get("head:goa")!.updatedAt).toBe(T0 + 60_000);
  });

  it("a hub that fails falls through to Firestore", async () => {
    hub.getCached.mockRejectedValue(new Error("down"));
    hub.putCached.mockRejectedValue(new Error("down"));
    expect((await get()).status).toBe(200);
    expect(readDoc).toHaveBeenCalledTimes(1);
  });
});

describe("GET /version", () => {
  it("names the service, the deployed version and the campuses, with CORS and no Firestore read", async () => {
    const req = new Request("https://w.example/version", { headers: { Origin: "https://a.example" } });
    const r = await worker.fetch(req, { ...env, WORKER_VERSION: "979323b8" }, ctx);
    expect(r.status).toBe(200);
    expect(r.headers.get("Content-Type")).toContain("application/json");
    expect(r.headers.get("Access-Control-Allow-Origin")).toBe("https://a.example");
    expect(r.headers.get("Vary")).toContain("Origin");
    expect(await r.json()).toEqual({ service: "pointer-heads", version: "979323b8", campuses: ["goa", "hyderabad", "pilani"] });
    expect(readDoc).not.toHaveBeenCalled();
  });

  it('says "dev" without WORKER_VERSION, and is GET only', async () => {
    expect(await (await call("/version")).json()).toMatchObject({ version: "dev" });
    expect((await call("/version", { method: "POST" })).status).toBe(404);
  });
});

describe("GET /live/:campus", () => {
  const fetchHub = vi.fn(async (_r: Request) => new Response("hub"));
  const hubEnv = {
    ...env,
    HUB: { idFromName: (n: string) => n, get: () => ({ fetch: fetchHub }) },
  } as any;
  const live = (path: string, headers: Record<string, string>) =>
    worker.fetch(new Request("https://w.example" + path, { headers }), hubEnv, ctx);
  const ws = { Upgrade: "websocket", "Sec-WebSocket-Protocol": "pointer, tok" };
  beforeEach(() => {
    verify.mockReset();
    fetchHub.mockClear();
  });

  it("404s on an unknown campus, 426s without an upgrade", async () => {
    expect((await live("/live/mars", ws)).status).toBe(404);
    expect((await live("/live/dubai", ws)).status).toBe(404);
    expect((await live("/live/goa", { "Sec-WebSocket-Protocol": "pointer, tok" })).status).toBe(426);
  });

  it("401s on a missing or bad token", async () => {
    expect((await live("/live/goa", { Upgrade: "websocket", "Sec-WebSocket-Protocol": "pointer" })).status).toBe(401);
    verify.mockRejectedValue(new Error("bad token"));
    expect((await live("/live/goa", ws)).status).toBe(401);
    expect(fetchHub).not.toHaveBeenCalled();
  });

  const STUDENT = student("goa");
  const ok = (over: Record<string, unknown> = {}) => ({ uid: "u9", email: STUDENT, emailVerified: true, ...over });

  it("403s an unverified email, a stranger, faculty; owners come from OWNER_EMAILS only", async () => {
    verify.mockResolvedValue(ok({ emailVerified: false }));
    expect((await live("/live/goa", ws)).status).toBe(403);
    verify.mockResolvedValue(ok({ email: "someone@gmail.com" }));
    expect((await live("/live/goa", ws)).status).toBe(403);
    verify.mockResolvedValue(ok({ email: "prof@goa.bits-pilani.ac.in" }));
    expect((await live("/live/goa", ws)).status).toBe(403);
    verify.mockResolvedValue(ok({ email: undefined }));
    expect((await live("/live/goa", ws)).status).toBe(403);
    expect(fetchHub).not.toHaveBeenCalled();
    verify.mockResolvedValue(ok({ email: "Owner@Gmail.com" }));
    expect((await live("/live/goa", ws)).status).toBe(403); // OWNER_EMAILS unset
    const withOwner = { ...hubEnv, OWNER_EMAILS: " x@y.z, owner@gmail.com " };
    const r = await worker.fetch(new Request("https://w.example/live/goa", { headers: ws }), withOwner, ctx);
    expect(await r.text()).toBe("hub");
  });

  it("lets a student of any campus reach the hub", async () => {
    verify.mockResolvedValue(ok({ email: student("hyderabad") }));
    expect(await (await live("/live/goa", ws)).text()).toBe("hub");
  });

  it("forwards to the campus hub with X-Uid, overriding a spoofed one, without the token", async () => {
    verify.mockResolvedValue(ok());
    const r = await live("/live/goa", { ...ws, "X-Uid": "evil" });
    expect(await r.text()).toBe("hub");
    expect(verify).toHaveBeenCalledWith("tok", "p");
    const fwd = fetchHub.mock.calls[0][0];
    expect(fwd.headers.get("X-Uid")).toBe("u9");
    expect(fwd.headers.get("Sec-WebSocket-Protocol")).toBe("pointer");
    expect(new URL(fwd.url).pathname).toBe("/live/goa");
  });

  it("forwards the verified email as X-Email, never a caller's", async () => {
    verify.mockResolvedValue(ok());
    await live("/live/goa", { ...ws, "X-Email": "evil@x.test" });
    expect(fetchHub.mock.calls[0][0].headers.get("X-Email")).toBe(STUDENT);
  });
});
