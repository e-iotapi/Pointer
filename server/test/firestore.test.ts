import { describe, it, expect, vi } from "vitest";
import { decodeValue, decodeDoc, readDoc, runCollectionGroupQuery } from "../src/firestore";

vi.mock("../src/google", () => ({
  getAccessToken: vi.fn(async () => "fake-token"),
}));

describe("decodeValue", () => {
  it("decodes primitives", () => {
    expect(decodeValue({ stringValue: "hi" })).toBe("hi");
    expect(decodeValue({ integerValue: "42" })).toBe(42);
    expect(decodeValue({ doubleValue: 1.5 })).toBe(1.5);
    expect(decodeValue({ booleanValue: true })).toBe(true);
    expect(decodeValue({ nullValue: null })).toBe(null);
  });

  it("decodes a nested map with an integer, an array, and null", () => {
    const value = {
      mapValue: {
        fields: {
          count: { integerValue: "5" },
          tags: { arrayValue: { values: [{ stringValue: "a" }, { nullValue: null }] } },
          missing: { nullValue: null },
        },
      },
    };
    expect(decodeValue(value)).toEqual({ count: 5, tags: ["a", null], missing: null });
  });
});

describe("decodeDoc", () => {
  it("decodes a document's fields into a plain object", () => {
    const doc = {
      name: "projects/x/databases/(default)/documents/courses/abc",
      fields: {
        title: { stringValue: "Algorithms" },
        credits: { integerValue: "4" },
      },
    };
    expect(decodeDoc(doc)).toEqual({ title: "Algorithms", credits: 4 });
  });
});

describe("readDoc", () => {
  const env = { PROJECT_ID: "proj", FIREBASE_SA: "{}" };

  it("returns null on 404", async () => {
    vi.stubGlobal("fetch", vi.fn(async () => new Response(null, { status: 404 })));
    const result = await readDoc("courses/missing", env as any);
    expect(result).toBeNull();
  });

  it("decodes the document on success", async () => {
    const body = JSON.stringify({ fields: { title: { stringValue: "X" } } });
    vi.stubGlobal("fetch", vi.fn(async () => new Response(body, { status: 200 })));
    const result = await readDoc("courses/abc", env as any);
    expect(result).toEqual({ title: "X" });
  });
});

describe("runCollectionGroupQuery", () => {
  const env = { PROJECT_ID: "proj", FIREBASE_SA: "{}" };
  const root = "projects/proj/databases/(default)/documents";

  it("posts a collection-group query (AND of equals), skips rows without a document, decodes the rest", async () => {
    const rows = [
      { readTime: "t" },
      { document: { name: `${root}/courses/CS F111/offerings/2026-1`, fields: { campus: { stringValue: "goa" } } } },
    ];
    const f = vi.fn(async (_u: string, _i: RequestInit) => new Response(JSON.stringify(rows)));
    vi.stubGlobal("fetch", f);
    const out = await runCollectionGroupQuery("offerings", [{ field: "campus", value: "goa" }, { field: "term", value: "2026-1" }], env as any);
    expect(out).toEqual([{ id: "2026-1", path: "courses/CS F111/offerings/2026-1", data: { campus: "goa" } }]);
    const [url, init] = f.mock.calls[0];
    expect(url).toBe(`https://firestore.googleapis.com/v1/${root}:runQuery`);
    expect(JSON.parse(init.body as string).structuredQuery).toEqual({
      from: [{ collectionId: "offerings", allDescendants: true }],
      where: {
        compositeFilter: {
          op: "AND",
          filters: [
            { fieldFilter: { field: { fieldPath: "campus" }, op: "EQUAL", value: { stringValue: "goa" } } },
            { fieldFilter: { field: { fieldPath: "term" }, op: "EQUAL", value: { stringValue: "2026-1" } } },
          ],
        },
      },
    });
  });

  it("uses a bare fieldFilter for one filter and throws on an error status", async () => {
    const f = vi.fn(async (_u: string, _i: RequestInit) => new Response("[]"));
    vi.stubGlobal("fetch", f);
    await runCollectionGroupQuery("offerings", [{ field: "campus", value: "goa" }], env as any);
    expect(JSON.parse(f.mock.calls[0][1].body as string).structuredQuery.where).toEqual({
      fieldFilter: { field: { fieldPath: "campus" }, op: "EQUAL", value: { stringValue: "goa" } },
    });
    vi.stubGlobal("fetch", vi.fn(async () => new Response("no", { status: 403 })));
    await expect(runCollectionGroupQuery("offerings", [], env as any)).rejects.toThrow("403");
  });
});
