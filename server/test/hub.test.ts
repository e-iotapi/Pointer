import { describe, it, expect, vi, beforeEach, afterEach } from "vitest";
import { DatabaseSync } from "node:sqlite";
import { CampusHub, diffVersions, markers } from "../src/hub";
import { readDoc } from "../src/firestore";
import { student } from "./accounts";

const S1 = student("goa"), S2 = student("goa", 1);

vi.mock("../src/firestore", () => ({ readDoc: vi.fn() }));

class FakeWs {
  sent: any[] = [];
  constructor(public tags: string[]) {}
  send(s: string) {
    this.sent.push(JSON.parse(s));
  }
}

function makeHub(campus = "goa", hubs: Record<string, any> = {}, kv = new Map<string, unknown>()) {
  const raw = new DatabaseSync(":memory:");
  const sockets: FakeWs[] = [];
  let alarm: number | null = null;
  const setAlarm = vi.fn(async (t: number) => void (alarm = t));
  const ctx = {
    storage: {
      kv,
      get: async (k: string) => kv.get(k),
      put: async (k: string, v: unknown) => void kv.set(k, v),
      getAlarm: async () => alarm,
      setAlarm,
      sql: {
        exec: (q: string, ...p: any[]) => {
          if (/^\s*CREATE/i.test(q)) {
            raw.exec(q);
            return { toArray: () => [] };
          }
          if (/^\s*SELECT/i.test(q)) {
            return { toArray: () => raw.prepare(q).all(...p).map((r) => ({ ...r })) };
          }
          raw.prepare(q).run(...p);
          return { toArray: () => [] };
        },
      },
    },
    getWebSockets: (tag?: string) => sockets.filter((s) => !tag || s.tags.includes(tag)),
    getTags: (ws: FakeWs) => ws.tags,
    blockConcurrencyWhile: async (f: () => Promise<void>) => f(),
  };
  const env = { HUB: { idFromName: (n: string) => n, get: (id: string) => hubs[id] } };
  const hub = new CampusHub(ctx as any, env as any);
  hubs[campus] = hub;
  const connect = async (uid: string, email?: string) => {
    const ws = new FakeWs(email ? [uid, `e:${email}`] : [uid]);
    sockets.push(ws);
    await hub.sendHello(ws as any, uid, campus);
    return ws;
  };
  const getMap = (table: string, col: string) =>
    new Map<string, number>(
      raw.prepare(`SELECT ${col}, v FROM ${table}`).all().map((r: any) => [String(r[col]), Number(r.v)]),
    );
  return {
    hub,
    ctx,
    raw,
    connect,
    setAlarm,
    clearAlarm: () => void (alarm = null),
    get inboxV() {
      return getMap("inbox", "email");
    },
    sharedMap: () =>
      new Map<string, { marker: string; body: string; updated_at: number }>(
        raw
          .prepare("SELECT k, marker, body, updated_at FROM shared_cache")
          .all()
          .map((r: any) => [String(r.k), { marker: String(r.marker), body: String(r.body), updated_at: Number(r.updated_at) }]),
      ),
    chunksList: () =>
      raw.prepare("SELECT k, idx, chunk FROM shared_cache_chunks ORDER BY k, idx").all() as Array<{
        k: string;
        idx: number;
        chunk: string;
      }>,
  };
}

beforeEach(() => {
  vi.mocked(readDoc).mockReset();
  vi.useFakeTimers();
  vi.setSystemTime(1_000_000);
});
afterEach(() => vi.useRealTimers());

describe("pure helpers", () => {
  it("diffVersions returns only moved or new paths", () => {
    expect(diffVersions({ a: 1, b: 2 }, { a: 1, b: 3, c: 1 })).toEqual({ b: 3, c: 1 });
    expect(diffVersions({ a: 1 }, { a: 1 })).toEqual({});
    expect(diffVersions({}, { a: 1 })).toEqual({ a: 1 });
  });

  it("markers hash the public contact, so a contact save moves a number (BRK-014)", () => {
    const a = markers({ v: { r: 1 }, contact: { contactName: "A", contactMethod: "whatsapp" } });
    const b = markers({ v: { r: 1 }, contact: { contactName: "B", contactMethod: "whatsapp" } });
    expect(a.r).toBe(1);
    expect(typeof a["#contact"]).toBe("number");
    expect(diffVersions(a, b)).toEqual({ "#contact": b["#contact"] });
    expect(markers({ v: { r: 1 } })).toEqual({ r: 1 });
  });
});

describe("CampusHub", () => {
  it("hello carries the head and the uid's me", async () => {
    vi.mocked(readDoc).mockResolvedValue({ catalog: 9, contact: { name: "x" }, v: { "a/b": 4 } });
    const { connect } = makeHub();
    const ws = await connect("u1");
    expect(ws.sent).toEqual([{ t: "hello", head: { "a/b": 4, "#contact": expect.any(Number) }, me: 0, roles: 0, inbox: 0 }]);
    expect(readDoc).toHaveBeenCalledWith("heads/goa", expect.anything());
  });

  it("hello carries scheme versions as o:<course|term>", async () => {
    vi.mocked(readDoc).mockResolvedValue({ v: { p: 1 }, offerings: { "CS F372|2026-27-1": 3, bad: "x" } });
    const { connect } = makeHub();
    const ws = await connect("u1");
    expect(ws.sent[0].head).toEqual({ p: 1, "o:CS F372|2026-27-1": 3 });
  });

  it("caches the head for 60s across hellos", async () => {
    vi.mocked(readDoc).mockResolvedValue({ v: { p: 1 } });
    const { connect } = makeHub();
    await connect("u1");
    await connect("u2");
    expect(readDoc).toHaveBeenCalledTimes(1);
    vi.setSystemTime(1_000_000 + 61_000);
    await connect("u3");
    expect(readDoc).toHaveBeenCalledTimes(2);
  });

  it("two pokes inside the window arm one alarm and cause one read", async () => {
    vi.mocked(readDoc).mockResolvedValue({ v: { p: 1 } });
    const { hub, connect, setAlarm } = makeHub();
    const ws = await connect("u1");
    vi.mocked(readDoc).mockClear();
    await hub.webSocketMessage(ws as any, JSON.stringify({ t: "poke", path: "p" }));
    await hub.webSocketMessage(ws as any, JSON.stringify({ t: "poke", path: "q" }));
    expect(setAlarm).toHaveBeenCalledTimes(1);
    expect(setAlarm).toHaveBeenCalledWith(1_000_000 + 1500);
    vi.mocked(readDoc).mockResolvedValue({ v: { p: 2 } });
    await hub.alarm();
    expect(readDoc).toHaveBeenCalledTimes(1);
  });

  it("a poke while an alarm is armed sets no new alarm", async () => {
    vi.mocked(readDoc).mockResolvedValue({});
    const { hub, connect, setAlarm } = makeHub();
    const ws = await connect("u1");
    const poke = (path: string) => hub.webSocketMessage(ws as any, JSON.stringify({ t: "poke", path }));
    await poke("p");
    vi.setSystemTime(1_000_000 + 1000);
    await poke("p");
    await poke("q");
    expect(setAlarm).toHaveBeenCalledTimes(1);
  });

  it("a poke right after the alarm fired re-arms, no sooner than the read gap", async () => {
    vi.mocked(readDoc).mockResolvedValue({});
    const { hub, connect, setAlarm, clearAlarm } = makeHub();
    const ws = await connect("u1");
    const poke = () => hub.webSocketMessage(ws as any, JSON.stringify({ t: "poke", path: "p" }));
    await poke();
    vi.setSystemTime(1_000_000 + 1500);
    clearAlarm();
    await hub.alarm();
    vi.setSystemTime(1_000_000 + 1600);
    await poke();
    expect(setAlarm).toHaveBeenCalledTimes(2);
    expect(setAlarm).toHaveBeenLastCalledWith(1_000_000 + 1500 + 20_000);
  });

  it("a failed hello read after the cache went old sends {}, not the old numbers", async () => {
    vi.mocked(readDoc).mockResolvedValueOnce({ v: { a: 1 } });
    const { hub, connect, ctx } = makeHub();
    await connect("u1");
    expect(ctx.storage.kv.get("campus")).toBe("goa");
    const put = vi.spyOn(ctx.storage, "put");
    vi.setSystemTime(1_000_000 + 61_000);
    vi.mocked(readDoc).mockRejectedValue(new Error("boom"));
    const w = await connect("u2");
    expect(w.sent[0].head).toEqual({});
    expect(put).not.toHaveBeenCalled(); // campus already stored
  });

  it("an existing alarm found after hibernation is not re-set", async () => {
    vi.mocked(readDoc).mockResolvedValue({});
    const { hub, ctx, connect, setAlarm } = makeHub();
    const ws = await connect("u1");
    await ctx.storage.setAlarm(1_000_000 + 900);
    setAlarm.mockClear();
    await hub.webSocketMessage(ws as any, JSON.stringify({ t: "poke", path: "p" }));
    expect(setAlarm).not.toHaveBeenCalled();
  });

  it("a failed hello read is not cached and does not seed what clients were told", async () => {
    vi.mocked(readDoc).mockRejectedValue(new Error("boom"));
    const { hub, connect } = makeHub();
    const w1 = await connect("u1");
    expect(w1.sent[0].head).toEqual({});
    vi.mocked(readDoc).mockResolvedValue({ v: { a: 1 } });
    const w2 = await connect("u2");
    expect(readDoc).toHaveBeenCalledTimes(2);
    expect(w2.sent[0].head).toEqual({ a: 1 });
    await hub.alarm();
    expect(w2.sent).toHaveLength(1); // last was seeded from the good read, so no diff
  });

  it("a failed hello read leaves last unseeded so the alarm broadcasts the full head", async () => {
    vi.mocked(readDoc).mockRejectedValue(new Error("boom"));
    const { hub, connect } = makeHub();
    const ws = await connect("u1");
    vi.mocked(readDoc).mockResolvedValue({ v: { a: 1 } });
    await hub.alarm();
    expect(ws.sent[1]).toEqual({ t: "head", v: { a: 1 } });
  });

  it("a failed alarm read retries in 5s, at most 3 times in a row", async () => {
    vi.mocked(readDoc).mockResolvedValue({ v: { a: 1 } });
    const { hub, connect, setAlarm } = makeHub();
    await connect("u1");
    vi.mocked(readDoc).mockRejectedValue(new Error("boom"));
    for (let i = 0; i < 3; i++) await hub.alarm();
    expect(setAlarm).toHaveBeenCalledTimes(3);
    expect(setAlarm).toHaveBeenLastCalledWith(1_000_000 + 5000);
    await hub.alarm();
    expect(setAlarm).toHaveBeenCalledTimes(3);
    // success resets the counter
    vi.mocked(readDoc).mockResolvedValue({ v: { a: 2 } });
    await hub.alarm();
    vi.mocked(readDoc).mockRejectedValue(new Error("boom"));
    await hub.alarm();
    expect(setAlarm).toHaveBeenCalledTimes(4);
  });

  it("alarm broadcasts only the diff, to every socket", async () => {
    vi.mocked(readDoc).mockResolvedValue({ v: { a: 1, b: 1 } });
    const { hub, connect } = makeHub();
    const w1 = await connect("u1");
    const w2 = await connect("u2");
    vi.mocked(readDoc).mockResolvedValue({ v: { a: 1, b: 2 } });
    await hub.alarm();
    expect(w1.sent[1]).toEqual({ t: "head", v: { b: 2 } });
    expect(w2.sent[1]).toEqual({ t: "head", v: { b: 2 } });
  });

  it("alarm with an unchanged head broadcasts nothing", async () => {
    vi.mocked(readDoc).mockResolvedValue({ v: { a: 1 } });
    const { hub, connect } = makeHub();
    const ws = await connect("u1");
    await hub.alarm();
    expect(ws.sent).toHaveLength(1);
  });

  it("alarm survives a Firestore error", async () => {
    vi.mocked(readDoc).mockResolvedValue({ v: { a: 1 } });
    const { hub, connect } = makeHub();
    const ws = await connect("u1");
    vi.mocked(readDoc).mockRejectedValue(new Error("boom"));
    await expect(hub.alarm()).resolves.toBeUndefined();
    expect(ws.sent).toHaveLength(1);
  });

  it("pokeMe bumps and reaches only that uid's sockets", async () => {
    vi.mocked(readDoc).mockResolvedValue({});
    const { hub, connect } = makeHub();
    const a1 = await connect("u1");
    const a2 = await connect("u1");
    const b = await connect("u2");
    await hub.webSocketMessage(a1 as any, JSON.stringify({ t: "pokeMe" }));
    vi.advanceTimersByTime(2_000);
    await hub.webSocketMessage(a2 as any, JSON.stringify({ t: "pokeMe" }));
    expect(a1.sent.slice(1)).toEqual([{ t: "me", v: 1 }, { t: "me", v: 2 }]);
    expect(a2.sent.slice(1)).toEqual([{ t: "me", v: 1 }, { t: "me", v: 2 }]);
    expect(b.sent).toHaveLength(1);
    const c = await connect("u1");
    expect(c.sent[0].me).toBe(2);
  });

  it("limits pokeMe per socket: another device of the same uid is not dropped", async () => {
    vi.mocked(readDoc).mockResolvedValue({});
    const { hub, connect } = makeHub();
    const phone = await connect("u1");
    const laptop = await connect("u1");
    await hub.webSocketMessage(phone as any, JSON.stringify({ t: "pokeMe" }));
    vi.advanceTimersByTime(500);
    await hub.webSocketMessage(laptop as any, JSON.stringify({ t: "pokeMe" }));
    await hub.webSocketMessage(phone as any, JSON.stringify({ t: "pokeMe" })); // same socket, too soon
    expect(phone.sent.slice(1)).toEqual([{ t: "me", v: 1 }, { t: "me", v: 2 }]);
  });

  it("drops a second pokeMe from the same socket within 2s", async () => {
    vi.mocked(readDoc).mockResolvedValue({});
    const { hub, connect } = makeHub();
    const a = await connect("u1");
    const b = await connect("u2");
    await hub.webSocketMessage(a as any, JSON.stringify({ t: "pokeMe" }));
    vi.advanceTimersByTime(1_999);
    await hub.webSocketMessage(a as any, JSON.stringify({ t: "pokeMe" }));
    await hub.webSocketMessage(b as any, JSON.stringify({ t: "pokeMe" }));
    expect(a.sent.slice(1)).toEqual([{ t: "me", v: 1 }]);
    expect(b.sent.slice(1)).toEqual([{ t: "me", v: 1 }]);
  });

  it("ignores frames over 1 KB", async () => {
    vi.mocked(readDoc).mockResolvedValue({});
    const { hub, connect } = makeHub();
    const ws = await connect("u1");
    await hub.webSocketMessage(ws as any, JSON.stringify({ t: "pokeMe", pad: "x".repeat(1024) }));
    expect(ws.sent).toHaveLength(1);
  });

  it("ignores junk messages", async () => {
    vi.mocked(readDoc).mockResolvedValue({});
    const { hub, connect, setAlarm } = makeHub();
    const ws = await connect("u1");
    await hub.webSocketMessage(ws as any, "not json");
    await hub.webSocketMessage(ws as any, new ArrayBuffer(2));
    await hub.webSocketMessage(ws as any, JSON.stringify({ t: "poke", path: 5 }));
    await hub.webSocketMessage(ws as any, JSON.stringify({ t: "nope" }));
    expect(setAlarm).not.toHaveBeenCalled();
    expect(ws.sent).toHaveLength(1);
  });

  describe("fan-out", () => {
    const poke = (hub: CampusHub, ws: any, extra: object = {}) =>
      hub.webSocketMessage(ws, JSON.stringify({ t: "poke", path: "p", ...extra }));

    async function three() {
      vi.mocked(readDoc).mockResolvedValue({ v: { p: 1 } });
      const hubs: Record<string, any> = {};
      const m = Object.fromEntries(["goa", "hyderabad", "pilani"].map((c) => [c, makeHub(c, hubs)]));
      for (const [c, h] of Object.entries(m)) await h.ctx.storage.put("campus", c);
      return m;
    }

    it("a poke naming another campus arms that campus's hub, not its own", async () => {
      const m = await three();
      const ws = await m.goa.connect("owner");
      await poke(m.goa.hub, ws, { campuses: ["hyderabad"] });
      expect(m.hyderabad.setAlarm).toHaveBeenCalledTimes(1);
      expect(m.goa.setAlarm).not.toHaveBeenCalled();
    });

    it("a poke without campuses arms the hub it came to (older apps)", async () => {
      const m = await three();
      const ws = await m.goa.connect("u");
      await poke(m.goa.hub, ws);
      expect(m.goa.setAlarm).toHaveBeenCalledTimes(1);
      expect(m.hyderabad.setAlarm).not.toHaveBeenCalled();
    });

    it("an every-campus poke arms all three hubs once each", async () => {
      const m = await three();
      const ws = await m.goa.connect("owner");
      await poke(m.goa.hub, ws, { campuses: ["goa", "hyderabad", "pilani"] });
      for (const h of Object.values(m)) expect(h.setAlarm).toHaveBeenCalledTimes(1);
    });

    it("unknown campuses are ignored, duplicates arm once, a burst fans out once per second", async () => {
      const m = await three();
      const ws = await m.goa.connect("owner");
      await poke(m.goa.hub, ws, { campuses: ["mars", "pilani", "pilani"] });
      expect(m.pilani.setAlarm).toHaveBeenCalledTimes(1);
      m.pilani.clearAlarm();
      await poke(m.goa.hub, ws, { campuses: ["hyderabad"] }); // inside the gap: dropped
      expect(m.hyderabad.setAlarm).not.toHaveBeenCalled();
      vi.setSystemTime(1_000_000 + 1100);
      await poke(m.goa.hub, ws, { campuses: ["hyderabad"] });
      expect(m.hyderabad.setAlarm).toHaveBeenCalledTimes(1);
    });

    it("a poke naming dubai (removed, 8b-3) arms no other hub", async () => {
      const m = await three();
      const ws = await m.goa.connect("owner");
      await poke(m.goa.hub, ws, { campuses: ["dubai"] });
      expect(m.hyderabad.setAlarm).not.toHaveBeenCalled();
      expect(m.pilani.setAlarm).not.toHaveBeenCalled();
    });

    it("each armed hub reads its own head once and pushes the moved marker to its own clients", async () => {
      const m = await three();
      const hyd = await m.hyderabad.connect("s");
      const owner = await m.goa.connect("owner");
      vi.mocked(readDoc).mockClear();
      await poke(m.goa.hub, owner, { campuses: ["hyderabad"] });
      vi.mocked(readDoc).mockResolvedValue({ v: { p: 2 } });
      m.hyderabad.clearAlarm();
      await m.hyderabad.hub.alarm();
      expect(readDoc).toHaveBeenCalledTimes(1);
      expect(readDoc).toHaveBeenCalledWith("heads/hyderabad", expect.anything());
      expect(hyd.sent.at(-1)).toEqual({ t: "head", v: { p: 2 } });
    });

    it("pokeUser tells the person's sockets on every campus, nobody else, and carries only a counter", async () => {
      const m = await three();
      const owner = await m.goa.connect("owner");
      const hyd = await m.hyderabad.connect("u2", S1);
      const phone = await m.hyderabad.connect("u2", S1);
      const other = await m.hyderabad.connect("u3", S2);
      const goa = await m.goa.connect("u4", S1);
      await m.goa.hub.webSocketMessage(owner as any, JSON.stringify({ t: "pokeUser", email: ` ${S1.toUpperCase()} ` }));
      for (const w of [hyd, phone, goa]) expect(w.sent.at(-1)).toEqual({ t: "roles", v: 1 });
      expect(other.sent.some((f) => f.t === "roles")).toBe(false);
    });

    it("pokeUser: a burst is one, 30 an hour per sender, none dropped for the target's sake; the counter shows at hello", async () => {
      const m = await three();
      const owner = await m.goa.connect("owner");
      const sam = await m.hyderabad.connect("u2", S1);
      const tell = () => m.goa.hub.webSocketMessage(owner as any, JSON.stringify({ t: "pokeUser", email: S1 }));
      await tell();
      await tell(); // same instant: the sender's gap
      expect(sam.sent.filter((f) => f.t === "roles")).toHaveLength(1);
      vi.setSystemTime(1_000_000 + 300);
      await tell(); // an appointment right after another is not swallowed
      expect(sam.sent.filter((f) => f.t === "roles")).toHaveLength(2);
      for (let i = 0; i < 40; i++) {
        vi.setSystemTime(1_000_000 + 2000 + i * 300);
        await tell();
      }
      expect(sam.sent.filter((f) => f.t === "roles")).toHaveLength(30); // the hourly cap
      vi.setSystemTime(1_000_000 + 3_700_000);
      await tell();
      expect(sam.sent.filter((f) => f.t === "roles")).toHaveLength(31);
      const again = await m.hyderabad.connect("u2", S1);
      expect(again.sent[0].roles).toBe(31);
      const stranger = await m.hyderabad.connect("u9", S2);
      expect(stranger.sent[0].roles).toBe(0);
    });

    it("pokeUser ignores a missing or oversized email", async () => {
      const m = await three();
      const owner = await m.goa.connect("owner");
      await m.goa.hub.webSocketMessage(owner as any, JSON.stringify({ t: "pokeUser" }));
      await m.goa.hub.webSocketMessage(owner as any, JSON.stringify({ t: "pokeUser", email: "a".repeat(300) }));
      expect(owner.sent).toHaveLength(1); // only its hello
    });
  });

  describe("hardening", () => {
    const STU = S1;
    const stubs = () => {
      const hubs: Record<string, any> = {};
      for (const c of ["hyderabad", "pilani"]) hubs[c] = { notifyUser: async () => {}, arm: async () => {} };
      return hubs;
    };
    const tell = (h: any, ws: any, email: string) => h.hub.webSocketMessage(ws, JSON.stringify({ t: "pokeUser", email }));

    it("pokeUser drops a non-student target: no roles row, no frame", async () => {
      vi.mocked(readDoc).mockResolvedValue({});
      const h = makeHub("goa", stubs());
      const owner = await h.connect("owner");
      const gmail = await h.connect("u2", "someone@gmail.com");
      const fac = await h.connect("u3", "prof@goa.bits-pilani.ac.in");
      await tell(h, owner, "someone@gmail.com");
      vi.setSystemTime(1_000_000 + 300);
      await tell(h, owner, "prof@goa.bits-pilani.ac.in");
      expect(gmail.sent.some((f) => f.t === "roles")).toBe(false);
      expect(fac.sent.some((f) => f.t === "roles")).toBe(false);
      expect((await h.connect("u4", "someone@gmail.com")).sent[0].roles).toBe(0);
    });

    it("a full sender table drops only the expired senders, so a live sender keeps its count", async () => {
      vi.mocked(readDoc).mockResolvedValue({});
      const h = makeHub("goa", stubs());
      const target = await h.connect("t", STU);
      const roles = () => target.sent.filter((f) => f.t === "roles").length;
      for (let i = 0; i < 400; i++) await tell(h, await h.connect(`old${i}`), STU); // t0: 400 senders
      vi.setSystemTime(1_000_000 + 1_800_000);
      const live = await h.connect("live");
      for (let i = 0; i < 30; i++) {
        vi.setSystemTime(1_000_000 + 1_800_000 + i * 300);
        await tell(h, live, STU);
      }
      for (let i = 0; i < 81; i++) await tell(h, await h.connect(`mid${i}`), STU); // 400 + 1 + 81 = 482
      for (let i = 0; i < 30; i++) await tell(h, await h.connect(`fill${i}`), STU); // table now at 512
      const before = roles();
      vi.setSystemTime(1_000_000 + 3_700_000); // the 400 are an hour old, the rest are not
      await tell(h, await h.connect("fresh"), STU);
      expect(roles()).toBe(before + 1);
      vi.setSystemTime(1_000_000 + 3_700_300);
      await tell(h, live, STU); // live already used its 30: still capped
      expect(roles()).toBe(before + 1);
    });

    it("the read gap survives hibernation (a new instance on the same storage)", async () => {
      vi.mocked(readDoc).mockResolvedValue({ v: { p: 1 } });
      const kv = new Map<string, unknown>();
      const a = makeHub("goa", {}, kv);
      await a.connect("u1");
      vi.setSystemTime(1_000_000 + 1500);
      await a.hub.alarm();
      expect(kv.get("lastReadAt")).toBe(1_000_000 + 1500);
      vi.setSystemTime(1_000_000 + 1600);
      const b = makeHub("goa", {}, kv); // same storage, fresh memory
      const ws = await b.connect("u1");
      await b.hub.webSocketMessage(ws as any, JSON.stringify({ t: "poke", path: "p" }));
      expect(b.setAlarm).toHaveBeenCalledWith(1_000_000 + 1500 + 20_000);
    });
  });

  it("a pokeUser right after a poke is not held back by the poke's fan-out gap", async () => {
    vi.mocked(readDoc).mockResolvedValue({ v: { p: 1 } });
    const hubs: Record<string, any> = {};
    const a = makeHub("goa", hubs), b = makeHub("hyderabad", hubs);
    hubs.pilani = { notifyUser: async () => {}, arm: async () => {} };
    await b.ctx.storage.put("campus", "hyderabad");
    const owner = await a.connect("owner");
    const sam = await b.connect("u2", S1);
    await a.hub.webSocketMessage(owner as any, JSON.stringify({ t: "poke", path: "grants", campuses: ["hyderabad"] }));
    await a.hub.webSocketMessage(owner as any, JSON.stringify({ t: "pokeUser", email: S1 }));
    expect(b.setAlarm).toHaveBeenCalledTimes(1);
    expect(sam.sent.filter((f) => f.t === "roles")).toHaveLength(1);
  });

  describe("inbox", () => {
    async function three() {
      vi.mocked(readDoc).mockResolvedValue({ v: { p: 1 } });
      const hubs: Record<string, any> = {};
      const m = Object.fromEntries(["goa", "hyderabad", "pilani"].map((c) => [c, makeHub(c, hubs)]));
      for (const [c, h] of Object.entries(m)) await h.ctx.storage.put("campus", c);
      return m;
    }
    const inboxFrames = (ws: { sent: any[] }) => ws.sent.filter((f) => f.t === "inbox");

    it("pokeInbox counts in SQLite on every hub and pushes {t:inbox, v} only to the target's sockets", async () => {
      const m = await three();
      const sender = await m.goa.connect("u1", S2);
      const hyd = await m.hyderabad.connect("u2", S1);
      const goa = await m.goa.connect("u2", S1);
      const other = await m.pilani.connect("u3", S2);
      await m.goa.hub.webSocketMessage(sender as any, JSON.stringify({ t: "pokeInbox", email: ` ${S1.toUpperCase()} ` }));
      for (const w of [hyd, goa]) expect(w.sent.at(-1)).toEqual({ t: "inbox", v: 1 });
      expect(inboxFrames(other)).toHaveLength(0);
      expect(inboxFrames(sender)).toHaveLength(0);
      for (const h of Object.values(m)) expect(h.inboxV.get(S1)).toBe(1);
      expect(sender.sent.some((f) => f.t === "roles")).toBe(false); // pokeInbox never moves roles
      const again = await m.pilani.connect("u2", S1);
      expect(again.sent[0]).toMatchObject({ t: "hello", inbox: 1, roles: 0 });
    });

    it("pokeInbox: 250 ms per socket, 30 an hour per sender, own counters apart from pokeUser", async () => {
      const m = await three();
      const sender = await m.goa.connect("u1");
      const sam = await m.hyderabad.connect("u2", S1);
      const tell = (t = "pokeInbox") => m.goa.hub.webSocketMessage(sender as any, JSON.stringify({ t, email: S1 }));
      await tell();
      await tell(); // same instant: the socket gap
      expect(inboxFrames(sam)).toHaveLength(1);
      await tell("pokeUser"); // same instant, other kind: not held back
      expect(sam.sent.filter((f) => f.t === "roles")).toHaveLength(1);
      for (let i = 0; i < 40; i++) {
        vi.setSystemTime(1_000_000 + 300 + i * 300);
        await tell();
      }
      expect(inboxFrames(sam)).toHaveLength(30);
      vi.setSystemTime(1_000_000 + 3_700_000);
      await tell();
      expect(inboxFrames(sam)).toHaveLength(31);
    });

    it("pokeInbox ignores a non-student, missing or oversized target", async () => {
      const m = await three();
      const sender = await m.goa.connect("u1");
      const gmail = await m.goa.connect("u2", "someone@gmail.com");
      const tell = (email?: string) => m.goa.hub.webSocketMessage(sender as any, JSON.stringify({ t: "pokeInbox", email }));
      await tell("someone@gmail.com");
      vi.setSystemTime(1_000_000 + 300);
      await tell("prof@goa.bits-pilani.ac.in");
      vi.setSystemTime(1_000_000 + 600);
      await tell();
      await tell("a".repeat(300));
      expect(inboxFrames(gmail)).toHaveLength(0);
      for (const h of Object.values(m)) expect(h.inboxV.size).toBe(0);
    });
  });

  describe("the saved head (shared_cache head:<campus>)", () => {
    /** The same storage under a new object: hibernation or a restart, so memory is gone. */
    const restarted = async (ctx: any) => {
      const ws = new FakeWs(["u9"]);
      await new CampusHub(ctx, {} as any).sendHello(ws as any, "u9", "goa");
      return ws;
    };

    it("answers a restarted hub's hello under 60 s from the read, then expires", async () => {
      vi.mocked(readDoc).mockResolvedValue({ catalog: 3, v: { p: 1 } });
      const { connect, ctx, sharedMap } = makeHub();
      await connect("u1");
      expect(sharedMap().get("head:goa")).toEqual({ marker: "ttl", body: '{"catalog":3,"v":{"p":1}}', updated_at: 1_000_000 });
      vi.setSystemTime(1_000_000 + 59_999);
      expect((await restarted(ctx)).sent[0].head).toEqual({ p: 1 });
      expect(readDoc).toHaveBeenCalledTimes(1);
      vi.setSystemTime(1_000_000 + 60_000);
      vi.mocked(readDoc).mockResolvedValue({ v: { p: 2 } });
      expect((await restarted(ctx)).sent[0].head).toEqual({ p: 2 });
      expect(readDoc).toHaveBeenCalledTimes(2);
    });

    it("never answers an alarm, which replaces it", async () => {
      vi.mocked(readDoc).mockResolvedValue({ v: { p: 1 } });
      const { hub, connect, sharedMap } = makeHub();
      const ws = await connect("u1");
      vi.setSystemTime(1_001_500);
      vi.mocked(readDoc).mockResolvedValue({ v: { p: 2 } });
      await hub.alarm();
      expect(ws.sent[1]).toEqual({ t: "head", v: { p: 2 } });
      expect(sharedMap().get("head:goa")).toMatchObject({ body: '{"v":{"p":2}}', updated_at: 1_001_500 });
    });

    it("an older read that lands late does not replace a newer one", async () => {
      const { hub } = makeHub();
      await hub.putCached("head:goa", "ttl", '{"v":{"p":2}}', 1_001_500);
      await hub.putCached("head:goa", "ttl", '{"v":{"p":1}}', 1_000_000);
      expect(await hub.getCached("head:goa")).toEqual({ marker: "ttl", body: '{"v":{"p":2}}', updatedAt: 1_001_500 });
    });

    it("a failed save still sends the hello", async () => {
      vi.mocked(readDoc).mockResolvedValue({ v: { p: 1 } });
      const { hub, connect } = makeHub();
      vi.spyOn(hub, "putCached").mockRejectedValue(new Error("full"));
      expect((await connect("u1")).sent[0].head).toEqual({ p: 1 });
    });
  });

  it("getCached/putCached round-trip in SQLite and overwrite", async () => {
    const { hub, sharedMap } = makeHub();
    expect(await hub.getCached("shared:notices:goa")).toBeNull();
    await hub.putCached("shared:notices:goa", "3", '{"a":1}');
    expect(await hub.getCached("shared:notices:goa")).toEqual({ marker: "3", body: '{"a":1}', updatedAt: 1_000_000 });
    vi.setSystemTime(1_000_500);
    await hub.putCached("shared:notices:goa", "4", '{"a":2}');
    expect(await hub.getCached("shared:notices:goa")).toEqual({ marker: "4", body: '{"a":2}', updatedAt: 1_000_500 });
    expect(sharedMap().size).toBe(1);
    await hub.putCached("shared:notices:goa", "5", '{"a":3}', 999_000);
    expect(await hub.getCached("shared:notices:goa")).toEqual({ marker: "5", body: '{"a":3}', updatedAt: 999_000 });
  });

  it("getCached/putCached gzips > 64 KB payloads and reads legacy uncompressed rows transparently", async () => {
    const { hub, raw, sharedMap } = makeHub();
    const big = JSON.stringify({ items: Array.from({ length: 1600 }, (_, i) => ({ courseId: `CS F${i}`, name: "Operating Systems" })) });
    expect(big.length).toBeGreaterThan(64 * 1024);
    await hub.putCached("shared:schemes:goa:2026-1", "1", big);
    const stored = sharedMap().get("shared:schemes:goa:2026-1")!;
    expect(stored.body.startsWith("gz:")).toBe(true);
    expect(stored.body.length).toBeLessThan(big.length);
    expect(await hub.getCached("shared:schemes:goa:2026-1")).toEqual({ marker: "1", body: big, updatedAt: 1_000_000 });

    // Legacy uncompressed single-row entry inserted directly into SQLite
    raw
      .prepare("INSERT INTO shared_cache (k, marker, body, updated_at) VALUES (?, ?, ?, ?)")
      .run("shared:legacy:goa", "7", '{"legacy":true}', 950_000);
    expect(await hub.getCached("shared:legacy:goa")).toEqual({ marker: "7", body: '{"legacy":true}', updatedAt: 950_000 });
  });

  it("getCached/putCached chunks > 2 MB incompressible payloads across 512 KB rows and cleans stale chunks on overwrite", async () => {
    const { hub, raw, sharedMap, chunksList } = makeHub();
    // Deterministic pseudo-random base64-safe payload (~2.2 MB) that stays > 1 MB even after gzip
    let seed = 0x12345678;
    const alphabet = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_";
    const chars = new Array<string>(2_200_000);
    for (let i = 0; i < chars.length; i++) {
      seed = (Math.imul(seed, 1664525) + 1013904223) >>> 0;
      chars[i] = alphabet[seed >>> 26];
    }
    const huge = chars.join("");
    const key = "shared:schemes:goa:2026-2";
    await hub.putCached(key, "10", huge);

    const manifest = sharedMap().get(key)!;
    expect(manifest.body).toMatch(/^__chunked__:[3-9]\d*$/);
    const chunkCount = Number(manifest.body.slice("__chunked__:".length));
    const storedChunks = chunksList();
    expect(storedChunks).toHaveLength(chunkCount);
    for (const c of storedChunks) expect(c.chunk.length).toBeLessThanOrEqual(512 * 1024);

    // Round-trip reconstructs the exact > 2 MB payload
    expect(await hub.getCached(key)).toEqual({ marker: "10", body: huge, updatedAt: 1_000_000 });

    // Overwriting with a smaller payload deletes all stale chunks
    vi.setSystemTime(1_001_000);
    await hub.putCached(key, "11", '{"small":true}');
    expect(chunksList()).toHaveLength(0);
    expect(await hub.getCached(key)).toEqual({ marker: "11", body: '{"small":true}', updatedAt: 1_001_000 });

    // Missing chunk or corrupt gzip returns null (cache miss) instead of throwing
    raw.prepare("INSERT INTO shared_cache (k, marker, body, updated_at) VALUES (?, ?, ?, ?)").run("bad:chunk", "1", "__chunked__:2", 1_000_000);
    raw.prepare("INSERT INTO shared_cache_chunks (k, idx, chunk) VALUES (?, ?, ?)").run("bad:chunk", 0, "only-one");
    expect(await hub.getCached("bad:chunk")).toBeNull();

    raw.prepare("INSERT INTO shared_cache (k, marker, body, updated_at) VALUES (?, ?, ?, ?)").run("bad:gz", "1", "gz:not-valid-gzip", 1_000_000);
    expect(await hub.getCached("bad:gz")).toBeNull();
  });

  it("notifyUser, notifyInbox, alarm, and pokeMe survive a throwing socket and still deliver to healthy sockets", async () => {
    vi.mocked(readDoc).mockResolvedValue({ v: { a: 1 } });
    const { hub, connect } = makeHub();
    const broken = await connect("u1", S1);
    const healthy = await connect("u1", S1);
    broken.send = () => {
      throw new Error("socket closed");
    };

    await expect(hub.notifyUser(S1)).resolves.toBeUndefined();
    expect(healthy.sent.at(-1)).toEqual({ t: "roles", v: 1 });

    await expect(hub.notifyInbox(S1)).resolves.toBeUndefined();
    expect(healthy.sent.at(-1)).toEqual({ t: "inbox", v: 1 });

    await expect(hub.webSocketMessage(healthy as any, JSON.stringify({ t: "pokeMe" }))).resolves.toBeUndefined();
    expect(healthy.sent.at(-1)).toEqual({ t: "me", v: 1 });

    vi.mocked(readDoc).mockResolvedValue({ v: { a: 2 } });
    await expect(hub.alarm()).resolves.toBeUndefined();
    expect(healthy.sent.at(-1)).toEqual({ t: "head", v: { a: 2 } });
  });
});

// The free plan gives a Worker 10 ms of CPU per request. Cloudflare's pages do not settle whether an object gets that
// or 30 s (docs/topics/04_quota_and_perf.md), so the hub is held to the 10. A crowded campus on a busy day: 500 open
// apps and a marker for every course. The best of many runs is the work itself; the slow ones are the test machine.
describe("CPU per event", () => {
  const LIMIT_MS = 10;
  const best = async (run: (i: number) => Promise<unknown>, n = 15) => {
    let ms = Infinity;
    for (let i = 0; i < n; i++) {
      const t = performance.now();
      await run(i);
      ms = Math.min(ms, performance.now() - t);
    }
    return ms;
  };
  const crowd = async () => {
    vi.useRealTimers(); // the clock is what is measured
    const v: Record<string, number> = Object.fromEntries(Array.from({ length: 1200 }, (_, i) => [`reviews/CS F${i}`, i]));
    vi.mocked(readDoc).mockImplementation(async () => ({ v: { ...v } }));
    const h = makeHub();
    let frames = 0;
    for (let i = 0; i < 500; i++) (await h.connect(`u${i}`)).send = () => void frames++;
    return { ...h, v, sent: () => frames };
  };

  it("one moved marker reaches 500 apps", async () => {
    const h = await crowd();
    await h.hub.alarm(); // the first read saves the head it compares with
    const before = h.sent();
    const ms = await best(async () => {
      h.v["reviews/CS F7"]++;
      await h.hub.alarm();
    });
    expect(h.sent() - before).toBe(15 * 500);
    expect(ms).toBeLessThan(LIMIT_MS);
  });

  it("an app that connects gets every marker, and a poke only arms the read", async () => {
    const h = await crowd();
    const ws = await h.connect("late");
    ws.send = () => {};
    expect(await best(() => h.hub.sendHello(ws as any, "late", "goa"))).toBeLessThan(LIMIT_MS);
    expect(await best((i) => h.hub.webSocketMessage(ws as any, JSON.stringify({ t: "poke", path: `reviews/${i}` })))).toBeLessThan(LIMIT_MS);
  });
});
