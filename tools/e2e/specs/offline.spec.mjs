// Offline from a fully closed state (web/pointer_sw.js, .github/scripts/sw_gen.mjs).
// The spec serves its own copy of build/web (an emulator build) on a port it
// can stop: stopping it is "the host is gone". The Auth emulator stays up,
// because an emulator build signs in again on every load (?as=).
import { createServer } from 'node:http';
import { cpSync, mkdtempSync, appendFileSync, readFileSync, writeFileSync } from 'node:fs';
import { readFile, stat } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { expect, test } from '@playwright/test';
import { createHash } from 'node:crypto';
import { gen } from '../../../.github/scripts/sw_gen.mjs';
import { assertNoErrors, installLocalCanvasKit, settled } from './helpers.mjs';

const BUILD_WEB = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..', '..', '..', 'build', 'web');
const PORT = 5071;
const BASE = `http://127.0.0.1:${PORT}`;
const mime = { '.html': 'text/html', '.js': 'application/javascript', '.json': 'application/json', '.wasm': 'application/wasm', '.png': 'image/png', '.ttf': 'font/ttf', '.otf': 'font/otf' };

function copyBuild(base = '/') {
  const dir = mkdtempSync(path.join(tmpdir(), 'pointer-sw-'));
  cpSync(BUILD_WEB, dir, { recursive: true });
  if (base !== '/') {
    const f = path.join(dir, 'index.html');
    writeFileSync(f, readFileSync(f, 'utf8').replace('<base href="/">', `<base href="${base}">`));
  }
  return dir;
}

// Static server with an SPA fallback; no-cache like the real hosts. [roots]
// maps a URL prefix to a build directory ({'/': dir}, or '/a/' and '/b/').
const served = { bytes: 0 }; // body bytes sent, to measure a first visit
function serve(roots) {
  const server = createServer(async (req, res) => {
    const url = new URL(req.url, BASE);
    const prefix = Object.keys(roots).find((p) => url.pathname.startsWith(p)) ?? '/';
    const root = roots[prefix] ?? Object.values(roots)[0];
    let file = path.join(root, decodeURIComponent(url.pathname.slice(prefix.length)));
    try {
      if ((await stat(file)).isDirectory()) file = path.join(file, 'index.html');
    } catch {
      file = path.join(root, 'index.html');
    }
    try {
      const body = await readFile(file);
      // An ETag like the real hosts', so a no-cache fetch revalidates with a 304.
      const etag = `"${createHash('sha1').update(body).digest('hex')}"`;
      if (req.headers['if-none-match'] === etag) return void res.writeHead(304, { ETag: etag }).end();
      served.bytes += body.length;
      res.writeHead(200, { 'Content-Type': mime[path.extname(file)] ?? 'application/octet-stream', 'Cache-Control': 'no-cache', ETag: etag });
      res.end(body);
    } catch {
      res.writeHead(404).end();
    }
  });
  return new Promise((ok) =>
    server.listen(PORT, '127.0.0.1', () =>
      ok(() => new Promise((done) => { server.close(done); server.closeAllConnections(); })),
    ),
  );
}

async function open(context, route, errors) {
  const page = await context.newPage();
  await installLocalCanvasKit(page);
  page.on('console', (m) => m.type() === 'error' && errors.push(m.text()));
  page.on('pageerror', (e) => errors.push(String(e)));
  await page.goto(`${BASE}${route}${route.includes('?') ? '&' : '?'}as=student_full`);
  await settled(page);
  return page;
}

async function home(page) {
  await expect(page.getByText('More', { exact: true })).toBeVisible({ timeout: 30_000 });
  await assertNoErrors(page);
}

// The worker has finished installing: its cache holds the whole build.
// (expect.poll, not waitForFunction: that one does not await an async predicate.)
const cached = (page, scope = '/') =>
  expect
    .poll(
      () =>
        page.evaluate(async (scope) => {
          const reg = await navigator.serviceWorker.getRegistration(scope);
          const names = (await caches.keys()).filter((k) => k.startsWith(`pointer-${scope}-`));
          if (!reg?.active || names.length !== 1) return false;
          const m = await (await fetch('pointer_manifest.json', { cache: 'no-store' })).json();
          // The whole precache plus one engine variant (its .js and .wasm).
          const urls = (await (await caches.open(names[0])).keys()).map((r) => r.url);
          return urls.length === m.files.length + m.ext.length + 2 && urls.some((u) => /\/canvaskit\/.*\.wasm$/.test(u));
        }, scope),
      { timeout: 120_000, intervals: [500] },
    )
    .toBe(true);

test.describe('offline from closed', () => {
  test.describe.configure({ timeout: 240_000 });

  test('Home and a second-tier screen open with the host gone', async ({ context }) => {
    const dir = copyBuild();
    gen(dir);
    const stop = await serve({ '/': dir });
    const errors = [];
    try {
      const first = await open(context, '/', errors);
      await home(first);
      await cached(first);
      console.log(`first visit, bytes served: ${served.bytes}`);
      const gstatic = await first.evaluate(async () => {
        const [name] = (await caches.keys()).filter((k) => k.startsWith('pointer-'));
        return (await (await caches.open(name)).keys()).map((r) => r.url).filter((u) => u.includes('gstatic.com/firebasejs/12.'));
      });
      expect(gstatic).toHaveLength(3);
      await first.close();
    } finally {
      await stop();
    }
    // The host is gone. Closed pages, a fresh open: the worker answers.
    const page = await open(context, '/', errors);
    expect(await page.evaluate(() => !!navigator.serviceWorker.controller)).toBe(true);
    await home(page);
    await page.goto(`${BASE}/calendar?as=student_full`);
    await settled(page);
    await page.waitForTimeout(500);
    expect((await page.locator('body').innerText()).trim().length).toBeGreaterThan(0);
    await expect(page.getByText('Continue with Google')).toHaveCount(0);
    await assertNoErrors(page);
    expect(errors.filter((e) => !/Failed to load resource|googletagmanager|net::ERR/.test(e)), 'console errors').toEqual([]);
  });

  // The real user: signed in yesterday, opens the app on a train with no ?as=.
  // An emulator build wipes the saved sign-in on every load (beforeFirebase), so
  // the spec turns that one deleteDatabase into a no-op to keep the session the
  // first visit saved; everything else is the production path.
  test('a signed-in user opens Home and a second-tier screen offline from closed, no ?as=', async ({ context }) => {
    await context.addInitScript(() => {
      const del = IDBFactory.prototype.deleteDatabase;
      IDBFactory.prototype.deleteDatabase = function (name) {
        return name === 'firebaseLocalStorageDb' ? del.call(this, 'pointer-unused-db') : del.call(this, name);
      };
    });
    const dir = copyBuild();
    gen(dir);
    const stop = await serve({ '/': dir });
    const errors = [];
    try {
      const first = await open(context, '/', errors);
      await home(first);
      await expect(first.getByText('Actual', { exact: true })).toBeVisible();
      await cached(first);
      await first.close();
    } finally {
      await stop();
    }
    await context.setOffline(true);
    // Neither emulator can answer, even if the browser could reach them.
    await context.route(/127\.0\.0\.1:(9099|8085)|localhost:(9099|8085)/, (r) => r.abort('internetdisconnected'));
    const page = await context.newPage();
    await installLocalCanvasKit(page);
    page.on('console', (m) => m.type() === 'error' && errors.push(m.text()));
    page.on('pageerror', (e) => errors.push(String(e)));
    await page.goto(`${BASE}/`);
    expect(await page.evaluate(() => !!navigator.serviceWorker.controller)).toBe(true);
    await expect(page.getByText('More', { exact: true })).toBeVisible({ timeout: 15_000 });
    await expect(page.getByText('Continue with Google')).toHaveCount(0);
    await expect(page.getByText('Actual', { exact: true })).toBeVisible();
    await assertNoErrors(page);
    await page.goto(`${BASE}/stats`);
    await settled(page);
    await page.waitForTimeout(500);
    expect((await page.locator('body').innerText()).trim().length).toBeGreaterThan(0);
    await expect(page.getByText('Continue with Google')).toHaveCount(0);
    await assertNoErrors(page);
  });

  test('a new build is picked up on the second open, with no console errors', async ({ context }) => {
    const a = copyBuild();
    gen(a);
    const b = copyBuild();
    appendFileSync(path.join(b, 'main.dart.js'), '\n//pointer-build-2\n');
    writeFileSync(path.join(b, 'version.json'), readFileSync(path.join(b, 'version.json'), 'utf8').replace('"version":"', '"version":"9.9.9+'));
    gen(b);
    const errors = [];
    const mainHas = (page) => page.evaluate(async () => (await (await fetch('main.dart.js')).text()).includes('//pointer-build-2'));
    const caches_ = (page) => page.evaluate(async () => (await caches.keys()).filter((k) => k.startsWith('pointer-')));
    let stop = await serve({ '/': a });
    try {
      const p1 = await open(context, '/', errors);
      await home(p1);
      await cached(p1);
      const [old] = await caches_(p1);
      await p1.close();
      await stop();
      stop = await serve({ '/': b }); // deploy build 2
      // Open 1 after the deploy: still the old build; the new worker installs and waits.
      const p2 = await open(context, '/', errors);
      await home(p2);
      expect(await mainHas(p2)).toBe(false);
      await expect
        .poll(() => p2.evaluate(async () => !!(await navigator.serviceWorker.getRegistration())?.waiting), { timeout: 120_000, intervals: [500] })
        .toBe(true);
      await p2.close();
      await new Promise((r) => setTimeout(r, 1500)); // the waiting worker activates once no page uses the old one
      // Open 2: the new build, the old cache gone.
      const p3 = await open(context, '/', errors);
      await home(p3);
      expect(await mainHas(p3)).toBe(true);
      const names = await caches_(p3);
      expect(names).toHaveLength(1);
      expect(names[0]).not.toBe(old);
      await p3.close();
    } finally {
      await stop();
    }
    expect(errors.filter((e) => !/googletagmanager/.test(e)), 'console errors').toEqual([]);
  });

  // /calculator/ and /beta/ share an origin: switching one off must leave the other alone.
  test('the kill switch of one scope leaves the other scope alone', async ({ context }) => {
    const a = copyBuild('/a/');
    gen(a);
    const b = copyBuild('/b/');
    gen(b);
    const errors = [];
    const stop = await serve({ '/a/': a, '/b/': b });
    try {
      for (const scope of ['/a/', '/b/']) {
        const p = await open(context, scope, errors);
        await cached(p, scope);
        await p.close();
      }
      const state = (page) =>
        page.evaluate(async () => ({
          regs: (await navigator.serviceWorker.getRegistrations()).map((g) => new URL(g.scope).pathname).sort(),
          caches: (await caches.keys()).map((k) => k.split('-')[1]).sort(),
        }));
      let p = await open(context, '/a/', errors);
      expect(await state(p)).toEqual({ regs: ['/a/', '/b/'], caches: ['/a/', '/b/'] });
      await p.close();
      writeFileSync(path.join(b, 'pointer_manifest.json'), '{"off":true}'); // kill /b/ only
      p = await open(context, '/b/', errors);
      await expect.poll(() => state(p), { timeout: 30_000 }).toEqual({ regs: ['/a/'], caches: ['/a/'] });
    } finally {
      await stop();
    }
  });
});
