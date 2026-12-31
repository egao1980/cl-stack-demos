// Check the static copy (static-host.js) where a site publishes it, with the pages around it.
//   node --experimental-websocket check-static.js SITE_ROOT PATH [OTHER_PATH...]
// SITE_ROOT is a directory, served here as GitHub Pages would below /site/, or the
// https address of the published site. PATH is the application in it, such as wasm-pwa/.
// OTHER_PATHs are pages the application's service worker must leave alone.
'use strict';
const fs = require('node:fs');
const http = require('node:http');
const os = require('node:os');
const path = require('node:path');
const zlib = require('node:zlib');
const { createHash } = require('node:crypto');
const { EDGE, sleep, check, until, launch, openTab, failures } = require('./drive.js');

const [root, app, ...others] = process.argv.slice(2);
const live = /^https:/.test(root);
const BASE = '/site/';

// What GitHub Pages does (read off its answers, 2026-12-31): gzip for the types it knows,
// ten minutes in the browser's cache, 304 for a known ETag, everything else as it is.
const PACKED = { '.html': 'text/html; charset=utf-8', '.js': 'application/javascript; charset=utf-8', '.css': 'text/css',
  '.wasm': 'application/wasm', '.webmanifest': 'application/manifest+json', '.json': 'application/json; charset=utf-8' };
const PLAIN = { '.png': 'image/png', '.svg': 'image/svg+xml', '.gz': 'application/gzip' };
function serve(directory) {
  const log = [];
  const server = http.createServer((request, response) => {
    const name = decodeURIComponent(new URL(request.url, 'http://x').pathname);
    let file = path.join(directory, name.slice(BASE.length));
    if (name.endsWith('/')) file = path.join(file, 'index.html');
    const answer = (status, headers, body = '') => { response.writeHead(status, headers).end(body); log.push({ name, status, bytes: body.length }); };
    if (!name.startsWith(BASE) || !file.startsWith(directory) || !fs.existsSync(file) || !fs.statSync(file).isFile()) return answer(404, {}, 'not found');
    let body = fs.readFileSync(file);
    const type = path.extname(file);
    const headers = { 'Content-Type': PACKED[type] ?? PLAIN[type] ?? 'application/octet-stream', 'Cache-Control': 'max-age=600',
      ETag: `"${createHash('sha256').update(body).digest('hex').slice(0, 16)}"` };
    if (request.headers['if-none-match'] === headers.ETag) return answer(304, headers);
    if (type in PACKED) { body = zlib.gzipSync(body); headers['Content-Encoding'] = 'gzip'; }
    return answer(200, headers, body);
  });
  return new Promise((resolve) => server.listen(0, '127.0.0.1', () => resolve({ log, origin: `http://127.0.0.1:${server.address().port}`,
    stop: () => new Promise((stopped) => { server.close(stopped); server.closeAllConnections(); }) })));
}

// The octets the site sends for the files of the first visit.
async function download(url, names) {
  let sum = 0;
  for (const name of new Set(names)) {
    sum += await new Promise((resolve, reject) => require('node:https').get(new URL(name, url), { headers: { 'Accept-Encoding': 'gzip, deflate, br, zstd' } }, (response) => {
      let octets = 0;
      response.on('data', (chunk) => { octets += chunk.length; }).on('end', () => resolve(octets));
    }).on('error', reject));
  }
  return sum;
}

(async () => {
  const profile = fs.mkdtempSync(path.join(os.tmpdir(), 'web-worker-pwa-static-'));
  const server = live ? null : await serve(path.resolve(root));
  const base = live ? root.replace(/\/*$/, '/') : `${server.origin}${BASE}`;
  const url = base + app;
  const STORED = 'This is the copy stored in this browser.';
  const FETCHED = 'Fetched from the server and stored in this browser.';
  let { cdp, quit } = await launch(EDGE, profile);
  try {
    console.log(`${live ? url : 'served as GitHub Pages does, below a directory'}, ${cdp.version}, a new profile`);
    console.log('1. the first visit');
    let tab = await openTab(cdp, url);
    check('a board from the site, stored', [await tab.edition(), await tab.rows(), await tab.origin()], ['Edition 1', 5, FETCHED]);
    check('the page says that it is always this edition', await tab.evaluate("document.getElementById('host').textContent.includes('always edition 1')"), true);
    check('cross-origin isolated', await tab.evaluate('crossOriginIsolated'), false);
    const first = await tab.results();
    const { active, scope } = await tab.evaluate('navigator.serviceWorker.ready.then((r) => ({ active: r.active.scriptURL, scope: r.scope }))');
    check('the service worker and its scope', [active, scope], [`${url}sw.js`, url]);
    const cached = await tab.evaluate("caches.keys().then((names) => Promise.all(names.filter((n) => n.startsWith('web-worker-pwa-')).map((n) => caches.open(n).then((c) => c.keys())))).then((all) => all.flat().map((r) => r.url))");
    check('everything it keeps is below that', [cached.length > 10, cached.filter((u) => !u.startsWith(url))], [true, []]);
    check('the board is not in it', cached.some((u) => u.includes('departures.json')), false);
    const { appId } = await tab.send('Page.getAppId');
    check('the identity of the application', appId, url);
    const { installabilityErrors } = await tab.send('Page.getInstallabilityErrors');
    check('what the browser has against installing it', installabilityErrors.map((e) => e.errorId), []);
    const log = server?.log.filter((r) => r.status === 200) ?? [];
    const octets = live ? await download(url, [...cached, `${url}sw.js`, `${url}api/departures.json`].filter((u) => !u.endsWith('index.html')))
      : log.reduce((sum, r) => sum + r.bytes, 0);
    if (server) check('requests that failed', server.log.filter((r) => r.status === 404).map((r) => r.name), []);
    console.log(`  the first visit: board on the page after ${Math.round(first.boardMs)} ms, ${octets} octets of files, WebAssembly memory ${first.memoryMiB} MiB`);
    await tab.refresh();
    check('Refresh', [await tab.edition(), await tab.origin(), await tab.failure()], ['Edition 1', FETCHED, null]);

    console.log('2. a reload');
    const before = server?.log.length;
    await tab.reload();
    check('the stored copy', [await tab.edition(), await tab.rows(), await tab.origin()], ['Edition 1', 5, STORED]);
    check('started from the cache', (await tab.results()).fromCache, true);
    if (server) { await sleep(500); check('files sent by the server', server.log.slice(before).filter((r) => r.status === 200).map((r) => r.name), []); }
    console.log(`  the board on the page after ${Math.round((await tab.results()).boardMs)} ms`);
    await tab.refresh();
    check('Refresh', [await tab.edition(), await tab.origin(), await tab.failure()], ['Edition 1', FETCHED, null]);

    console.log('3. the other pages of the site, with this service worker registered');
    for (const other of others) {
      const { targetId } = await cdp.send('Target.createTarget', { url: base + other });
      const { sessionId } = await cdp.send('Target.attachToTarget', { targetId, flatten: true });
      const evaluate = async (expression) => (await cdp.send('Runtime.evaluate', { expression, awaitPromise: true, returnByValue: true }, sessionId)).result.value;
      await until(`${other} to load`, () => evaluate(`document.readyState === 'complete' && location.href === ${JSON.stringify(base + other)}`));
      if (other.startsWith('wasm-')) await until(`${other} to register its own service worker`, () => evaluate('navigator.serviceWorker.getRegistration().then((r) => !!r?.active)'));
      const got = await evaluate(`(async () => {
        const status = performance.getEntriesByType('navigation')[0].responseStatus;
        const own = (await navigator.serviceWorker.getRegistration())?.scope ?? null;
        return { status, controller: navigator.serviceWorker.controller?.scriptURL ?? null, own, text: document.body.innerText.length > 100 };
      })()`);
      check(other || '(the index)', [got.status, (got.controller ?? '').startsWith(url), got.own === url, got.text], [200, false, false, true]);
      await cdp.send('Target.closeTarget', { targetId });
    }
    check('the application again', await (async () => { await tab.reload(); return [await tab.edition(), await tab.origin()]; })(), ['Edition 1', STORED]);

    console.log(`4. the browser is closed, ${live ? 'the name of the site does not resolve any more' : 'the server is stopped'}, the browser starts again`);
    await quit();
    if (server) await server.stop();
    ({ cdp, quit } = await launch(EDGE, profile, live ? [`--host-resolver-rules=MAP ${new URL(base).hostname} ~NOTFOUND`] : []));
    tab = await openTab(cdp, url);
    check('the stored copy', [await tab.edition(), await tab.rows(), await tab.origin()], ['Edition 1', 5, STORED]);
    console.log(`  the board on the page after ${Math.round((await tab.results()).boardMs)} ms`);
    console.log(`  a plain fetch of the document: ${await tab.evaluate("fetch('api/departures.json').then((r) => `answered from the browser's HTTP cache, ${r.status}`, (e) => `fails, ${e}`)")}`);
    await tab.refresh();
    const failure = await tab.failure();
    console.log(`  Refresh: ${failure}`);
    check('the condition, and the board is still there', [failure?.split(':')[0], await tab.edition(), await tab.rows()], ['HTTP-CONNECTION-ERROR', 'Edition 1', 5]);
  } finally {
    await quit();
    await until('the browser to leave its profile', () => {
      try { fs.rmSync(profile, { recursive: true, force: true }); return true; } catch { return false; }
    });
  }
  console.log(failures() ? `${failures()} FAILED` : 'all passed');
  process.exit(failures() ? 1 : 0);
})().catch((error) => { console.error('FAILED', error); process.exit(1); });
