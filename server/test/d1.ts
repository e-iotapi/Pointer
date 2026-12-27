// A D1Database stand-in over node:sqlite, with the real migration applied, so the Worker's SQL runs for real.
import { DatabaseSync, type SQLInputValue } from "node:sqlite";
import { readFileSync } from "node:fs";
import { vi } from "vitest";

const MIGRATION = new URL("../migrations/0001_init.sql", import.meta.url);

export function fakeD1() {
  const raw = new DatabaseSync(":memory:");
  raw.exec(readFileSync(MIGRATION, "utf8"));
  const stmt = (sql: string, args: SQLInputValue[] = []) => ({
    sql,
    args,
    bind: (...a: SQLInputValue[]) => stmt(sql, a),
    all: async () => ({ results: raw.prepare(sql).all(...args).map((r) => ({ ...r })), success: true, meta: {} }),
    first: async (col?: string) => {
      const r = raw.prepare(sql).get(...args) as Record<string, unknown> | undefined;
      return r ? (col ? r[col] : { ...r }) : null;
    },
    run: async () => ({ success: true, meta: { changes: Number(raw.prepare(sql).run(...args).changes) } }),
  });
  type Stmt = ReturnType<typeof stmt>;
  const batches: Stmt[][] = [];
  const db = {
    prepare: (sql: string) => stmt(sql),
    batch: async (list: Stmt[]) => {
      batches.push(list);
      raw.exec("BEGIN");
      try {
        const out = [];
        for (const s of list) out.push(await s.run());
        raw.exec("COMMIT");
        return out;
      } catch (e) {
        raw.exec("ROLLBACK");
        throw e;
      }
    },
  };
  return { db: db as unknown as D1Database, raw, batches };
}

/** A CampusHub stand-in holding only the read-shield RPCs. */
export function fakeHub() {
  const rows = new Map<string, { marker: string; body: string; updatedAt: number }>();
  return {
    rows,
    getCached: vi.fn(async (k: string) => rows.get(k) ?? null),
    putCached: vi.fn(async (k: string, marker: string, body: string) => void rows.set(k, { marker, body, updatedAt: Date.now() })),
  };
}
