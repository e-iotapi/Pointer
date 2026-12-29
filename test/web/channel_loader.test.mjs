// The channel loader in web/index.html (QA-25), run against fake browser objects.
import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import vm from 'node:vm';

const html = readFileSync(new URL('../../web/index.html', import.meta.url), 'utf8');
const code = html
  .split('<!-- channel-loader -->')[1]
  .split('<!-- /channel-loader -->')[0]
  .replace(/<\/?script>/g, '');

const store = (init = {}) => {
  const m = { ...init };
  return {
    getItem: (k) => (k in m ? m[k] : null),
    setItem: (k, v) => { m[k] = String(v); },
    removeItem: (k) => { delete m[k]; },
  };
};

const SHELL = '<!DOCTYPE html><html><head><!-- channel-loader --></head><body><script src="/beta/flutter_bootstrap.js"></script></body></html>';
const EXPECTED_WRITE = SHELL + '<template data-ptr-discard>';

function run({ path = '/calculator/home', search = '', hash = '', opt = null, tries = null,
  shell = { status: 200, responseText: SHELL }, win = {} } = {}) {
  const local = store(opt === null ? {} : { 'pointer.betaOptIn': opt });
  const session = store(tries === null ? {} : { 'pointer.betaTries': tries });
  const out = { written: [], urls: [], fetched: [], listeners: [] };
  const window = { ...win, addEventListener: (n, f) => out.listeners.push([n, f]) };
  const ctx = {
    window,
    location: { pathname: path, search, hash },
    history: { replaceState: (_a, _b, u) => out.urls.push(u) },
    localStorage: local,
    sessionStorage: session,
    document: { open() {}, close() {}, write: (h) => out.written.push(h) },
    XMLHttpRequest: class {
      open(_m, u) { out.fetched.push(u); }
      send() { Object.assign(this, shell); }
    },
  };
  vm.runInNewContext(code, ctx);
  return { ...out, window, session };
}

test('no saved choice: stable, nothing fetched', () => {
  const r = run();
  assert.deepEqual(r.fetched, []);
  assert.equal(r.window.__pointerChannel, 'stable');
  assert.equal(r.window.__pointerOverride, false);
});

test('opted in: the beta shell is written over the page', () => {
  const r = run({ opt: '1' });
  assert.deepEqual(r.fetched, ['/beta/shell']);
  assert.deepEqual(r.written, [EXPECTED_WRITE]);
  assert.equal(r.window.__pointerChannel, 'beta');
  assert.equal(r.session.getItem('pointer.betaTries'), '1');
});

test('opted out, or a bare 0, stays stable', () => {
  assert.deepEqual(run({ opt: '0' }).written, []);
});

test('?channel=beta is a one-off: beta with no saved choice, query stripped, other params kept', () => {
  const r = run({ search: '?a=1&channel=beta&b=2', hash: '#x' });
  assert.deepEqual(r.written, [EXPECTED_WRITE]);
  assert.deepEqual(r.urls, ['/calculator/home?a=1&b=2#x']);
  assert.equal(r.window.__pointerOverride, true);
});

test('?channel=stable beats an opt-in and fetches nothing', () => {
  const r = run({ opt: '1', search: '?channel=stable' });
  assert.deepEqual(r.fetched, []);
  assert.deepEqual(r.urls, ['/calculator/home']);
  assert.equal(r.window.__pointerChannel, 'stable');
});

test('a missing shell or a 200 that is not a page stays stable', () => {
  assert.deepEqual(run({ opt: '1', shell: { status: 404, responseText: '' } }).written, []);
  assert.deepEqual(run({ opt: '1', shell: { status: 200, responseText: 'ok' } }).written, []);
  assert.equal(run({ opt: '1', shell: { status: 404, responseText: '' } }).session.getItem('pointer.betaTries'), null);
});

test('a 200 landing page (Pages fallback for a missing shell) is rejected: stable keeps running', () => {
  const r = run({ opt: '1', shell: { status: 200, responseText: '<!DOCTYPE html><html><body>Pointer landing</body></html>' } });
  assert.deepEqual(r.written, []);
  assert.equal(r.session.getItem('pointer.betaTries'), null);
  assert.equal(r.window.__pointerChannel, 'stable');
  for (const responseText of ['<!-- channel-loader -->', '<script src="/beta/flutter_bootstrap.js"></script>']) {
    assert.deepEqual(run({ opt: '1', shell: { status: 200, responseText } }).written, []);
  }
});

test('two beta loads without a first frame stop trying this tab session', () => {
  assert.deepEqual(run({ opt: '1', tries: '1' }).written, [EXPECTED_WRITE]);
  assert.deepEqual(run({ opt: '1', tries: '2' }).written, []);
});

test('the swapped-in shell does nothing but clear the count on the first frame', () => {
  const r = run({ opt: '1', win: { __pointerShell: 'beta' } });
  assert.deepEqual(r.fetched, []);
  assert.deepEqual(r.written, []);
  assert.equal(r.listeners[0][0], 'flutter-first-frame');
});

test('staging, localhost and /beta/ paths are untouched', () => {
  for (const path of ['/', '/home', '/beta/home']) {
    const r = run({ path, opt: '1', search: '?channel=beta' });
    assert.deepEqual(r.fetched, []);
    assert.equal(r.window.__pointerChannel, undefined);
  }
});

test('blocked storage does not throw', () => {
  const ctx = { window: { addEventListener() {} }, location: { pathname: '/calculator/', search: '', hash: '' },
    history: {}, sessionStorage: store(), document: {}, XMLHttpRequest: class {},
    localStorage: { getItem() { throw new Error('blocked'); } } };
  vm.runInNewContext(code, ctx);
});

// The rest of index.html in the beta shell: no stable worker, no stable font preloads.
test('beta shell: the offline worker script never reaches the manifest or serviceWorker', async () => {
  const sw = html.split('<!-- Offline from closed')[1].split('</script>')[0].split('<script>')[1];
  for (const shell of ['beta', undefined]) {
    let fetched = false;
    const ctx = {
      window: { __pointerShell: shell, addEventListener: (_n, f) => setTimeout(f, 0) },
      document: { baseURI: 'https://x/calculator/' },
      navigator: { serviceWorker: {} },
      fetch: () => { fetched = true; return Promise.reject(new Error('stop')); },
      URL, setTimeout: (f) => f(), requestIdleCallback: (f) => f(), self: {}, console,
    };
    vm.runInNewContext(sw, ctx);
    await new Promise((r) => setImmediate(r));
    assert.equal(fetched, shell !== 'beta', `shell=${shell}`);
  }
});

test('no document.write guards around the font preloads (the beta rewrite is documented)', () => {
  const head = html.split('<base ')[1].split('</head>')[0];
  assert.ok(!/document\.write\('(<!--|-->)'\)/.test(head));
  assert.match(html, /href="assets\/fonts\/Montserrat-Bold\.ttf"/);
});

test('loader avoids parser no-op document.open() and web/index.html has no closing </template>', () => {
  const exec = code.replace(/\/\/[^\n]*/g, '');
  assert.ok(!/<\/template>/i.test(html));
  assert.ok(!/\bdocument\.open\s*\(/.test(exec));
});

test('first-frame splash fade hides all #ptr-loading elements', () => {
  assert.match(html, /querySelectorAll\(['"]#ptr-loading['"]\)/);
});
