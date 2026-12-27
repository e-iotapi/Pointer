// The Node built-ins test/d1.ts uses, typed here so the tests need no @types/node (tsconfig types are workerd's).
declare module "node:sqlite" {
  export type SQLInputValue = null | number | bigint | string | Uint8Array;
  export class DatabaseSync {
    constructor(path: string);
    exec(sql: string): void;
    prepare(sql: string): {
      all(...params: SQLInputValue[]): Record<string, unknown>[];
      get(...params: SQLInputValue[]): Record<string, unknown> | undefined;
      run(...params: SQLInputValue[]): { changes: number | bigint };
    };
  }
}
declare module "node:fs" {
  export function readdirSync(path: string | URL): string[];
  export function readFileSync(path: URL, encoding: "utf8"): string;
}
declare module "node:url" {
  export function fileURLToPath(url: string | URL): string;
}
interface ImportMeta {
  url: string;
}
