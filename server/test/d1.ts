// A D1Database stand-in over node:sqlite, with the real migration applied, so the Worker's SQL runs for real.
import { DatabaseSync, type SQLInputValue } from "node:sqlite";
import { readdirSync, readFileSync } from "node:fs";
import { fileURLToPath } from "node:url";
import { vi } from "vitest";

/** `folder`: the Worker's migrations under `server/` (`logs_migrations` for pointer-logs). */
export function fakeD1(folder = "migrations") {
  const MIGRATIONS_DIR = new URL(`../${folder}/`, import.meta.url);
  const raw = new DatabaseSync(":memory:");
  const files = readdirSync(fileURLToPath(MIGRATIONS_DIR))
    .filter((f) => f.endsWith(".sql"))
    .sort();
  for (const file of files) {
    raw.exec(readFileSync(new URL(file, MIGRATIONS_DIR), "utf8"));
  }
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
    putCached: vi.fn(async (k: string, marker: string, body: string, updatedAt = Date.now()) =>
      void rows.set(k, { marker, body, updatedAt }),
    ),
  };
}
