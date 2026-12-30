// What the crawler, the sentinel and visitAndCheck know about routes: test/app/route_contract.txt,
// contracts/flows.toml (personas, denied personas, redirects) and tools/e2e/route_params.json.
import { readFileSync } from 'node:fs';
import { join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { CONTRACT, REGISTRY, loadToml, parseRoutes } from '../flows/check.mjs';

export const ROOT = fileURLToPath(new URL('../..', import.meta.url));
export const PARAMS_FILE = 'tools/e2e/route_params.json';

let reg;
export const loadRegistry = () => (reg ??= loadToml(join(ROOT, REGISTRY)));
export const loadContract = () => parseRoutes(readFileSync(join(ROOT, CONTRACT), 'utf8'));
export const loadParams = () => JSON.parse(readFileSync(join(ROOT, PARAMS_FILE), 'utf8'));

/// Where [path] ends up after the app's own rewrites ([[redirects]] and [[redirect_aliases]]):
/// an exact `from` wins, else the longest `from` prefix keeps the rest of the path.
export function expectedPath(path, registry = loadRegistry()) {
  const rules = [...(registry.redirects ?? []), ...(registry.redirect_aliases ?? [])];
  const exact = rules.find((r) => r.from === path);
  if (exact) return exact.to;
  const pre = rules.filter((r) => r.from !== '/' && path.startsWith(`${r.from}/`)).sort((a, b) => b.from.length - a.from.length)[0];
  return pre ? pre.to + path.slice(pre.from.length) : path;
}

/// [{ route, flow, personas, denied }] for every contract route a flow owns (redirect-only routes excluded).
export function routeTable(registry = loadRegistry(), contract = loadContract()) {
  const out = [];
  for (const route of contract) {
    const f = (registry.flows ?? []).find((x) => (x.routes ?? []).includes(route));
    if (f) out.push({ route, flow: f.id, personas: f.personas ?? [], denied: f.denied_personas ?? [] });
  }
  return out;
}

const PARAM_RE = /:([A-Za-z]+)/g;

/// The value for [name] on [route] as [persona]: route override, then persona override, then default.
/// A value may be a string, { "<persona>": value, "*": value } or { "query": {collection, field, value} }.
function lookup(params, route, name, persona) {
  const key = `:${name}`;
  let v = params.routes?.[route]?.[key] ?? params.defaults?.[key];
  if (v && typeof v === 'object' && !v.query) v = v[persona] ?? v['*'];
  return v;
}

/// Fills [route]'s :params for [persona]. [resolveQuery]({collection, field, value}) -> doc id, for
/// ids the seed generates. Throws (loudly) when a param has no value.
export async function resolveRoute(route, { persona = '*', params = loadParams(), resolveQuery } = {}) {
  let out = route;
  for (const [, name] of route.matchAll(PARAM_RE)) {
    let v = lookup(params, route, name, persona);
    if (v && typeof v === 'object' && v.query) {
      if (!resolveQuery) throw new Error(`${route}: :${name} needs a Firestore lookup and no resolver was given`);
      v = await resolveQuery(v.query);
      if (!v) throw new Error(`${route}: :${name} lookup ${JSON.stringify(lookup(params, route, name, persona).query)} found no document (is the seed loaded?)`);
    }
    if (typeof v !== 'string' || !v) throw new Error(`${route}: :${name} is not mapped in ${PARAMS_FILE}`);
    out = out.replace(`:${name}`, v);
  }
  return out;
}

/// Every :param in [contract] that route_params.json cannot fill (static check, no lookups).
export function unmappedParams(contract = loadContract(), params = loadParams()) {
  const missing = [];
  for (const route of contract)
    for (const [, name] of route.matchAll(PARAM_RE)) {
      const v = lookup(params, route, name, '*');
      if (!(typeof v === 'string' && v) && !(v && v.query)) missing.push(`${route} :${name}`);
    }
  return missing;
}

/// Path of a URL, decoded (Flutter keeps "EEE F311" as EEE%20F311).
export const pathOf = (url) => decodeURIComponent(new URL(url, 'http://x').pathname);
