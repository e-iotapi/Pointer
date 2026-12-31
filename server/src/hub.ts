import { DurableObject } from "cloudflare:workers";
import { readDoc, type Env } from "./firestore";

type Versions = Record<string, number>;

export const HEAD_TTL_MS = 60_000;
/** `shared_cache` key of the campus head doc (JSON), shared by `hello`, the alarm and `GET /heads`. */
export const headKey = (campus: string) => `head:${campus}`;
const ALARM_DELAY_MS = 1_500;
const MIN_READ_GAP_MS = 20_000;
const RETRY_MS = 5_000;
const POKE_ME_GAP_MS = 2_000;
const MAX_FRAME = 1024;
const MAX_RETRIES = 3;
const FANOUT_GAP_MS = 1_000; // per socket: pokes that reach other campuses' hubs
const USER_GAP_MS = 250; // per socket: pokeUser frames
const USER_POKES_PER_HOUR = 30; // per sender: pokeUser frames (an appointer does a few an hour; a stranger's cost is capped)
const MAX_SENDERS = 512;
const GZIP_THRESHOLD_BYTES = 64 * 1024;
const CHUNK_SIZE = 512 * 1024;
const GZIP_PREFIX = "gz:";
const CHUNKED_PREFIX = "__chunked__:";
const encoder = new TextEncoder();

async function gzipToBase64(text: string): Promise<string> {
  const input = encoder.encode(text);
  const stream = new Blob([input]).stream().pipeThrough(new CompressionStream("gzip"));
  const bytes = new Uint8Array(await new Response(stream).arrayBuffer());
  let binary = "";
  for (let i = 0; i < bytes.length; i += 0x8000) {
    binary += String.fromCharCode(...bytes.subarray(i, i + 0x8000));
  }
  return GZIP_PREFIX + btoa(binary);
}

async function gunzipFromBase64(encoded: string): Promise<string> {
  const binary = atob(encoded.slice(GZIP_PREFIX.length));
  const bytes = new Uint8Array(binary.length);
  for (let i = 0; i < binary.length; i++) bytes[i] = binary.charCodeAt(i);
  const stream = new Blob([bytes]).stream().pipeThrough(new DecompressionStream("gzip"));
  return new Response(stream).text();
}

export const CAMPUSES = ["goa", "hyderabad", "pilani"];
const STUDENT = new RegExp(`^[fhp][0-9]{4}[0-9]+@(${CAMPUSES.join("|")})[.]bits-pilani[.]ac[.]in$`);
/** A student address (f/h/p, batch year, id) at one of the Worker's campuses. */
export const isStudentEmail = (email: string) => STUDENT.test(email);
const campusHub = (env: Env, campus: string) => env.HUB.get(env.HUB.idFromName(campus)) as unknown as CampusHub;

/** Paths in `next` whose version differs from `prev` (new paths count as moved). */
export function diffVersions(prev: Versions, next: Versions): Versions {
  const out: Versions = {};
  for (const [k, v] of Object.entries(next)) if (prev[k] !== v) out[k] = v;
  return out;
}

const numbers = (m: unknown, prefix = ""): [string, number][] =>
  m && typeof m === "object"
    ? Object.entries(m)
        .filter(([, n]) => typeof n === "number")
        .map(([k, n]) => [prefix + k, n as number])
    : [];

/** A 31-bit hash of `x`'s JSON, so a change to a head field that is not a counter still moves a number. */
export const hashOf = (x: unknown): number => {
  let h = 0;
  for (const ch of JSON.stringify(x)) h = (Math.imul(h, 31) + ch.charCodeAt(0)) | 0;
  return h & 0x7fffffff;
};

/**
 * The head doc's `v` map (marker path -> version), its scheme versions as
 * `o:<course|term>` (owner, 2026-10-06), and a hash of the public contact as `#contact` (BRK-014), numbers only;
 * other head fields never leave.
 */
export const markers = (d: Record<string, unknown> | null): Versions =>
  Object.fromEntries([
    ...numbers(d?.v),
    ...numbers(d?.offerings, "o:"),
    ...(d?.contact && typeof d.contact === "object" ? [["#contact", hashOf(d.contact)] as [string, number]] : []),
  ]);

export class CampusHub extends DurableObject<Env> {
  private cache: { head: Versions; at: number } | null = null;
  private last: Versions | null = null; // what clients were last told
  private armed = false; // an alarm is pending (in memory; re-checked via getAlarm after hibernation)
  private lastReadAt = 0;
  private retries = 0;
  private pokeMeAt = new WeakMap<WebSocket, number>(); // socket (device) -> last admitted pokeMe; resets on hibernation
  private fanoutAt = new WeakMap<WebSocket, number>(); // socket -> last poke it fanned out to other hubs
  private userAt = new WeakMap<WebSocket, number>(); // socket -> last pokeUser admitted
  private sent = new Map<string, { from: number; n: number }>(); // sender uid -> pokeUser count this hour
  private inboxAt = new WeakMap<WebSocket, number>(); // socket -> last pokeInbox admitted
  private inboxSent = new Map<string, { from: number; n: number }>(); // sender uid -> pokeInbox count this hour

  constructor(ctx: DurableObjectState, env: Env) {
    super(ctx, env);
    ctx.storage.sql.exec("CREATE TABLE IF NOT EXISTS users (uid TEXT PRIMARY KEY, v INTEGER NOT NULL DEFAULT 0)");
    // How many times each person's roles were announced (every hub counts them: pokeUser reaches every campus).
    ctx.storage.sql.exec("CREATE TABLE IF NOT EXISTS roles (email TEXT PRIMARY KEY, v INTEGER NOT NULL DEFAULT 0)");
    // How many times each person's inbox was poked (like roles: pokeInbox reaches every hub).
    ctx.storage.sql.exec("CREATE TABLE IF NOT EXISTS inbox (email TEXT PRIMARY KEY, v INTEGER NOT NULL DEFAULT 0)");
    // Read shield (`shared_cache.ts`): one body per key, valid while its marker matches the head.
    ctx.storage.sql.exec(
      "CREATE TABLE IF NOT EXISTS shared_cache (k TEXT PRIMARY KEY, marker TEXT NOT NULL, body TEXT NOT NULL, updated_at INTEGER NOT NULL)"
    );
    // Overflow chunks when a (gzipped) shared_cache payload exceeds CHUNK_SIZE, staying under the 2 MB DO SQLite row limit.
    ctx.storage.sql.exec(
      "CREATE TABLE IF NOT EXISTS shared_cache_chunks (k TEXT NOT NULL, idx INTEGER NOT NULL, chunk TEXT NOT NULL, PRIMARY KEY (k, idx))"
    );
  }

  async fetch(req: Request): Promise<Response> {
    const campus = new URL(req.url).pathname.split("/").pop()!;
    const uid = req.headers.get("X-Uid");
    if (!uid || req.headers.get("Upgrade") !== "websocket") return new Response("expected websocket", { status: 426 });
    const { 0: client, 1: server } = new WebSocketPair();
    const email = req.headers.get("X-Email")?.toLowerCase();
    this.ctx.acceptWebSocket(server, email ? [uid, `e:${email}`] : [uid]);
    await this.sendHello(server, uid, campus);
    return new Response(null, { status: 101, webSocket: client, headers: { "Sec-WebSocket-Protocol": "pointer" } });
  }

  async sendHello(ws: WebSocket, uid: string, campus: string): Promise<void> {
    if ((await this.ctx.storage.get<string>("campus")) !== campus) await this.ctx.storage.put("campus", campus);
    let head: Versions;
    let good: Versions | null = null; // a head that really came from Firestore
    const now = Date.now();
    if (this.cache && now - this.cache.at < HEAD_TTL_MS) head = good = this.cache.head;
    else {
      try {
        // After hibernation or a restart the saved copy still answers, under the same limit.
        const saved = await this.getCached(headKey(campus)).catch(() => null);
        if (saved && now - saved.updatedAt < HEAD_TTL_MS) {
          head = good = markers(JSON.parse(saved.body));
          this.cache = { head, at: saved.updatedAt };
        } else head = good = await this.readHead(campus);
      } catch {
        head = {}; // the copies here are older than HEAD_TTL_MS: better nothing than a number that may be behind
      }
    }
    this.last ??= (await this.ctx.storage.get<Versions>("last")) ?? good;
    const email = this.ctx.getTags(ws).find((t) => t.startsWith("e:"))?.slice(2);
    ws.send(JSON.stringify({ t: "hello", head, me: this.me(uid), roles: email ? this.rolesV(email) : 0, inbox: email ? this.inboxV(email) : 0 }));
  }

  /** One Firestore read of the head, kept in memory and in `shared_cache`; aged from before the read. */
  private async readHead(campus: string): Promise<Versions> {
    const at = Date.now();
    const doc = (await readDoc(`heads/${campus}`, this.env)) ?? {};
    const head = markers(doc);
    this.cache = { head, at };
    await this.putCached(headKey(campus), "ttl", JSON.stringify(doc), at).catch(() => {}); // only costs a later read
    return head;
  }

  private rolesV(email: string): number {
    const rows = this.ctx.storage.sql.exec("SELECT v FROM roles WHERE email = ?", email).toArray();
    return rows.length ? Number(rows[0].v) : 0;
  }

  private inboxV(email: string): number {
    const rows = this.ctx.storage.sql.exec("SELECT v FROM inbox WHERE email = ?", email).toArray();
    return rows.length ? Number(rows[0].v) : 0;
  }

  /** Like notifyUser, for the person's inbox. */
  async notifyInbox(email: string): Promise<void> {
    this.ctx.storage.sql.exec("INSERT INTO inbox (email, v) VALUES (?, 1) ON CONFLICT(email) DO UPDATE SET v = v + 1", email);
    const out = JSON.stringify({ t: "inbox", v: this.inboxV(email) });
    for (const s of this.ctx.getWebSockets(`e:${email}`)) {
      try {
        s.send(out);
      } catch {}
    }
  }

  async getCached(key: string): Promise<{ marker: string; body: string; updatedAt: number } | null> {
    const rows = this.ctx.storage.sql.exec("SELECT marker, body, updated_at FROM shared_cache WHERE k = ?", key).toArray();
    if (!rows.length) return null;
    const marker = String(rows[0].marker);
    const updatedAt = Number(rows[0].updated_at);
    let raw = String(rows[0].body);
    if (raw.startsWith(CHUNKED_PREFIX)) {
      const count = Number(raw.slice(CHUNKED_PREFIX.length));
      if (!Number.isInteger(count) || count <= 0) return null;
      const parts = this.ctx.storage.sql
        .exec("SELECT idx, chunk FROM shared_cache_chunks WHERE k = ? ORDER BY idx", key)
        .toArray();
      if (parts.length !== count) return null;
      for (let i = 0; i < count; i++) {
        if (Number(parts[i].idx) !== i) return null;
      }
      raw = parts.map((p) => String(p.chunk)).join("");
    }
    if (raw.startsWith(GZIP_PREFIX)) {
      try {
        return { marker, body: await gunzipFromBase64(raw), updatedAt };
      } catch {
        return null;
      }
    }
    return { marker, body: raw, updatedAt };
  }

  async putCached(key: string, marker: string, body: string, updatedAt?: number): Promise<void> {
    // Perform async compression before any SQL write so chunk deletion + replacement happen synchronously.
    const stored = encoder.encode(body).byteLength > GZIP_THRESHOLD_BYTES ? await gzipToBase64(body) : body;
    const at = updatedAt ?? Date.now();
    // An isolate's slow head read must not replace the newer head an alarm saved meanwhile.
    if (key.startsWith("head:")) {
      const [old] = this.ctx.storage.sql.exec("SELECT updated_at FROM shared_cache WHERE k = ?", key).toArray();
      if (old && Number(old.updated_at) > at) return;
    }
    this.ctx.storage.sql.exec("DELETE FROM shared_cache_chunks WHERE k = ?", key);
    if (stored.length > CHUNK_SIZE) {
      const count = Math.ceil(stored.length / CHUNK_SIZE);
      for (let i = 0; i < count; i++) {
        this.ctx.storage.sql.exec(
          "INSERT INTO shared_cache_chunks (k, idx, chunk) VALUES (?, ?, ?)",
          key,
          i,
          stored.slice(i * CHUNK_SIZE, (i + 1) * CHUNK_SIZE),
        );
      }
      this.ctx.storage.sql.exec(
        "INSERT INTO shared_cache (k, marker, body, updated_at) VALUES (?, ?, ?, ?) ON CONFLICT(k) DO UPDATE SET marker = excluded.marker, body = excluded.body, updated_at = excluded.updated_at",
        key,
        marker,
        `${CHUNKED_PREFIX}${count}`,
        at,
      );
      return;
    }
    this.ctx.storage.sql.exec(
      "INSERT INTO shared_cache (k, marker, body, updated_at) VALUES (?, ?, ?, ?) ON CONFLICT(k) DO UPDATE SET marker = excluded.marker, body = excluded.body, updated_at = excluded.updated_at",
      key,
      marker,
      stored,
      at,
    );
  }

  /** The per-socket gap and per-sender hourly cap shared by pokeUser and pokeInbox (each with its own counters). */
  private admit(ws: WebSocket, at: WeakMap<WebSocket, number>, sent: Map<string, { from: number; n: number }>): boolean {
    const now = Date.now();
    if (now - (at.get(ws) ?? -Infinity) < USER_GAP_MS) return false;
    at.set(ws, now);
    const uid = this.ctx.getTags(ws)[0];
    let c = sent.get(uid);
    if (!c || now - c.from >= 3_600_000) {
      for (const [k, v] of sent) if (now - v.from >= 3_600_000) sent.delete(k);
      if (sent.size >= MAX_SENDERS) sent.delete(sent.keys().next().value!);
      sent.set(uid, (c = { from: now, n: 0 }));
    }
    return ++c.n <= USER_POKES_PER_HOUR;
  }

  /** Called by a poked hub (any campus): count the change and tell the person's sockets here. */
  async notifyUser(email: string): Promise<void> {
    this.ctx.storage.sql.exec("INSERT INTO roles (email, v) VALUES (?, 1) ON CONFLICT(email) DO UPDATE SET v = v + 1", email);
    const out = JSON.stringify({ t: "roles", v: this.rolesV(email) });
    for (const s of this.ctx.getWebSockets(`e:${email}`)) {
      try {
        s.send(out);
      } catch {}
    }
  }

  /** A write moved this campus's head: arm one read (a no-op while one is already due). */
  async arm(): Promise<void> {
    // ponytail: reads are capped at one per MIN_READ_GAP_MS (~4.3k/day per campus under abuse); no per-path limit
    if (this.armed) return;
    this.armed = true;
    if ((await this.ctx.storage.getAlarm()) !== null) return;
    if (!this.lastReadAt) this.lastReadAt = (await this.ctx.storage.get<number>("lastReadAt")) ?? 0;
    const now = Date.now();
    await this.ctx.storage.setAlarm(Math.max(now + ALARM_DELAY_MS, this.lastReadAt + MIN_READ_GAP_MS));
  }

  private me(uid: string): number {
    const rows = this.ctx.storage.sql.exec("SELECT v FROM users WHERE uid = ?", uid).toArray();
    return rows.length ? Number(rows[0].v) : 0;
  }

  async webSocketMessage(ws: WebSocket, raw: string | ArrayBuffer): Promise<void> {
    if (typeof raw !== "string" || raw.length > MAX_FRAME) return;
    let msg: { t?: unknown; path?: unknown; campuses?: unknown; email?: unknown };
    try {
      msg = JSON.parse(raw);
    } catch {
      return;
    }
    if (msg.t === "poke" && typeof msg.path === "string" && msg.path.length <= 256) {
      // The writer says which heads it moved (`campuses`; absent = its own). Each named hub arms its own read, so a
      // write on another campus, or on every campus (grants, terms, roles), reaches those campuses' clients too.
      const own = await this.ctx.storage.get<string>("campus");
      const named = Array.isArray(msg.campuses) ? msg.campuses.filter((c): c is string => CAMPUSES.includes(c as string)) : [];
      const targets = named.length ? [...new Set(named)] : own ? [own] : [];
      const now = Date.now();
      const far = now - (this.fanoutAt.get(ws) ?? -Infinity) >= FANOUT_GAP_MS;
      if (targets.some((c) => c !== own) && far) this.fanoutAt.set(ws, now);
      for (const c of targets) {
        if (c === own) await this.arm();
        else if (far) await campusHub(this.env, c).arm();
      }
    } else if ((msg.t === "pokeUser" || msg.t === "pokeInbox") && typeof msg.email === "string" && msg.email.length <= 254) {
      // The appointer (pokeUser) or sender (pokeInbox) tells every hub that this person's roles or inbox changed.
      // No data travels: the worst a stranger can do is make the target re-read their own roles or inbox; one
      // sender gets USER_POKES_PER_HOUR of each, and the target's app coalesces what arrives.
      const inbox = msg.t === "pokeInbox";
      if (!this.admit(ws, inbox ? this.inboxAt : this.userAt, inbox ? this.inboxSent : this.sent)) return;
      const email = msg.email.trim().toLowerCase();
      if (!isStudentEmail(email)) return; // appointees and inbox targets are always students
      const own = await this.ctx.storage.get<string>("campus");
      const notify = inbox ? "notifyInbox" : "notifyUser";
      await Promise.all(CAMPUSES.map((c) => (c === own ? this : campusHub(this.env, c))[notify](email)));
    } else if (msg.t === "pokeMe") {
      const uid = this.ctx.getTags(ws)[0];
      const now = Date.now();
      if (now - (this.pokeMeAt.get(ws) ?? -Infinity) < POKE_ME_GAP_MS) return;
      this.pokeMeAt.set(ws, now);
      this.ctx.storage.sql.exec(
        "INSERT INTO users (uid, v) VALUES (?, 1) ON CONFLICT(uid) DO UPDATE SET v = v + 1",
        uid
      );
      const out = JSON.stringify({ t: "me", v: this.me(uid) });
      for (const s of this.ctx.getWebSockets(uid)) {
        try {
          s.send(out);
        } catch {}
      }
    }
  }

  async alarm(): Promise<void> {
    this.armed = false;
    this.lastReadAt = Date.now();
    await this.ctx.storage.put("lastReadAt", this.lastReadAt);
    const campus = await this.ctx.storage.get<string>("campus");
    if (!campus) return;
    let next: Versions;
    try {
      next = await this.readHead(campus); // never the saved copy: a poke says it is behind
    } catch {
      if (this.retries++ < MAX_RETRIES) {
        this.armed = true;
        await this.ctx.storage.setAlarm(Date.now() + RETRY_MS);
      }
      return;
    }
    this.retries = 0;
    const prev = this.last ?? (await this.ctx.storage.get<Versions>("last")) ?? {};
    const diff = diffVersions(prev, next);
    this.last = next;
    await this.ctx.storage.put("last", next);
    if (!Object.keys(diff).length) return;
    const out = JSON.stringify({ t: "head", v: diff });
    for (const s of this.ctx.getWebSockets()) {
      try {
        s.send(out);
      } catch {}
    }
  }

  webSocketClose(ws: WebSocket, code: number): void {
    try {
      ws.close(code === 1005 ? 1000 : code);
    } catch {}
  }
}
