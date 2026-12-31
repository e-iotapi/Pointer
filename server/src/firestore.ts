import { getAccessToken } from "./google";

export interface Env {
  PROJECT_ID: string;
  FIREBASE_SA: string;
  ALLOWED_ORIGINS?: string;
  OWNER_EMAILS?: string; // secret: comma-separated owner addresses allowed on /live besides students
  HUB: DurableObjectNamespace;
  DB?: D1Database; // Lane 3: telemetry and learned defaults (`migrations/`)
  ANON_HMAC_SECRET?: string; // secret: keys the daily anon id and tag voter hashes
  POSTHOG_API_KEY?: string; // secret: prod only; unset = no forwarding
  POSTHOG_HOST?: string;
  WORKER_VERSION?: string; // set per deploy (`--var WORKER_VERSION:<sha>`); `GET /version` says "dev" without it
}

export type FirestoreValue =
  | { nullValue: null }
  | { booleanValue: boolean }
  | { integerValue: string }
  | { doubleValue: number }
  | { stringValue: string }
  | { timestampValue: string }
  | { mapValue: { fields?: Record<string, FirestoreValue> } }
  | { arrayValue: { values?: FirestoreValue[] } };

export interface FirestoreDoc {
  name?: string;
  fields?: Record<string, FirestoreValue>;
}

export function decodeValue(v: FirestoreValue): unknown {
  if ("nullValue" in v) return null;
  if ("booleanValue" in v) return v.booleanValue;
  if ("integerValue" in v) return Number(v.integerValue);
  if ("doubleValue" in v) return v.doubleValue;
  if ("stringValue" in v) return v.stringValue;
  if ("timestampValue" in v) return v.timestampValue;
  if ("mapValue" in v) {
    const fields = v.mapValue.fields ?? {};
    const out: Record<string, unknown> = {};
    for (const [k, fv] of Object.entries(fields)) out[k] = decodeValue(fv);
    return out;
  }
  if ("arrayValue" in v) {
    return (v.arrayValue.values ?? []).map(decodeValue);
  }
  return undefined;
}

export function decodeDoc(doc: FirestoreDoc): Record<string, unknown> {
  const out: Record<string, unknown> = {};
  for (const [k, v] of Object.entries(doc.fields ?? {})) out[k] = decodeValue(v);
  return out;
}

export async function readDoc(path: string, env: Env): Promise<Record<string, unknown> | null> {
  const token = await getAccessToken(env.FIREBASE_SA);
  const url = `https://firestore.googleapis.com/v1/projects/${env.PROJECT_ID}/databases/(default)/documents/${path.split("/").map(encodeURIComponent).join("/")}`;
  const res = await fetch(url, { headers: { Authorization: `Bearer ${token}` } });
  if (res.status === 404) return null;
  if (!res.ok) throw new Error(`firestore read failed: ${res.status}`);
  const doc = (await res.json()) as FirestoreDoc;
  return decodeDoc(doc);
}

type Filter = { fieldFilter: { field: { fieldPath: string }; op: "EQUAL"; value: { stringValue: string } } };

/** Every document of collection group `collectionId` whose fields equal `filters` (one runQuery; 1 read per match). */
export async function runCollectionGroupQuery(
  collectionId: string,
  filters: Array<{ field: string; value: string }>,
  env: Env,
): Promise<Array<{ id: string; path: string; data: Record<string, unknown> }>> {
  const token = await getAccessToken(env.FIREBASE_SA);
  const root = `projects/${env.PROJECT_ID}/databases/(default)/documents`;
  const ff: Filter[] = filters.map((f) => ({ fieldFilter: { field: { fieldPath: f.field }, op: "EQUAL", value: { stringValue: f.value } } }));
  const where = ff.length === 1 ? ff[0] : ff.length ? { compositeFilter: { op: "AND", filters: ff } } : undefined;
  const res = await fetch(`https://firestore.googleapis.com/v1/${root}:runQuery`, {
    method: "POST",
    headers: { Authorization: `Bearer ${token}`, "Content-Type": "application/json" },
    body: JSON.stringify({ structuredQuery: { from: [{ collectionId, allDescendants: true }], ...(where ? { where } : {}) } }),
  });
  if (!res.ok) throw new Error(`firestore query failed: ${res.status}`);
  const rows = (await res.json()) as Array<{ document?: FirestoreDoc }>;
  return rows.flatMap((r) => {
    if (!r.document?.name) return [];
    const path = r.document.name.slice(root.length + 1);
    return [{ id: path.split("/").pop()!, path, data: decodeDoc(r.document) }];
  });
}
