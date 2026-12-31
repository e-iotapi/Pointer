// Request and response helpers both Workers use.
export const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { "Content-Type": "application/json" } });
export const isPlain = (x: unknown): x is Record<string, unknown> => typeof x === "object" && x !== null && !Array.isArray(x);

/** The JSON body, refused past `max` bytes whatever Content-Length claims. */
export async function readJson(req: Request, max: number): Promise<{ body: unknown } | Response> {
  if (Number(req.headers.get("Content-Length") ?? 0) > max) return json({ error: "too large" }, 413);
  const reader = req.body?.getReader();
  const chunks: Uint8Array[] = [];
  let n = 0;
  for (;;) {
    const r = reader ? await reader.read() : { done: true as const, value: undefined };
    if (r.done) break;
    n += r.value.byteLength;
    if (n > max) {
      await reader!.cancel();
      return json({ error: "too large" }, 413);
    }
    chunks.push(r.value);
  }
  const buf = new Uint8Array(n);
  let o = 0;
  for (const c of chunks) buf.set(c, (o += c.byteLength) - c.byteLength);
  try {
    return { body: JSON.parse(new TextDecoder().decode(buf)) };
  } catch {
    return json({ error: "bad json" }, 400);
  }
}
