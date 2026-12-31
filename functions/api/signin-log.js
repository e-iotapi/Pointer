// Cloudflare Pages Function: a failed sign-in, sent by the app
// (lib/core/diag/sign_in_log.dart), written to this deployment's real-time
// logs with where it came from. Holds no address; stores nothing.
// Everything in functions/ ships with the site, so its test is test/functions/signin_log.test.mjs.

// The app posts to its own origin (docs/topics/01_topology_and_env.md).
const ORIGINS = ['https://pointer-bits-pilani.pages.dev', 'https://pointer-staging.web.app'];
const LOCAL = /^http:\/\/(localhost|127\.0\.0\.1)(:\d{1,5})?$/;
const MAX_BYTES = 4096; // the app's longest entry is about 1 KB

const text = (n) => (v) => typeof v === 'string' && v.length <= n;
const count = (v) => Number.isInteger(v) && v >= 0;
// The fields of signInEntry() and what each holds.
const FIELDS = {
  outcome: (v) => v === 'failed' || v === 'ok',
  stage: text(40),
  code: text(80),
  message: text(1000), // cut to 300, then addresses are blanked, which can lengthen it
  attempt: count,
  ms: count,
  ua: text(400),
  device: text(40),
  browser: text(40),
  standalone: (v) => typeof v === 'boolean',
  path: text(40),
};

const valid = (e) =>
  e !== null && typeof e === 'object' && !Array.isArray(e) && 'outcome' in e && 'stage' in e &&
  Object.entries(e).every(([k, v]) => Object.hasOwn(FIELDS, k) && FIELDS[k](v));

// shortcut: counted per isolate, so the true limit is a few times higher; use a
// Cloudflare rate-limiting rule if that ever matters. A campus shares few
// addresses, hence 30 and not 3.
const PER_MINUTE = 30;
const MAX_ADDRESSES = 1000;
const seen = new Map(); // address -> { from, n }

function tooMany(address, now) {
  let c = seen.get(address);
  if (!c || now - c.from >= 60_000) {
    seen.delete(address);
    if (seen.size >= MAX_ADDRESSES) seen.delete(seen.keys().next().value);
    seen.set(address, (c = { from: now, n: 0 }));
  }
  return ++c.n > PER_MINUTE;
}

const reply = (status, headers) => new Response(null, { status, headers });

export async function onRequest({ request }) {
  if (request.method !== 'POST') return reply(405, { Allow: 'POST' });
  const origin = request.headers.get('Origin') ?? '';
  if (!ORIGINS.includes(origin) && !LOCAL.test(origin)) return reply(403);
  if (tooMany(request.headers.get('CF-Connecting-IP') ?? '', Date.now())) return reply(429, { 'Retry-After': '60' });
  if (Number(request.headers.get('Content-Length') ?? 0) > MAX_BYTES) return reply(413);
  const body = await request.arrayBuffer();
  if (body.byteLength > MAX_BYTES) return reply(413);
  let entry;
  try {
    // No Content-Type check: sendBeacon sends the JSON as text/plain.
    entry = JSON.parse(new TextDecoder().decode(body));
  } catch {
    return reply(400);
  }
  if (!valid(entry)) return reply(400);
  const cf = request.cf ?? {};
  console.log(JSON.stringify({ signin: entry, country: cf.country, colo: cf.colo, asn: cf.asOrganization }));
  return reply(204);
}
