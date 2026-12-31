// Use the application in a headless browser as a person would: a first visit, a reload, a
// start with the server stopped, an update. Check what it shows, measure it, take the
// frames of the video.
//   node --experimental-websocket measure.js SITE_DIR OUT_DIR [BROWSER_EXE]
// Writes OUT_DIR/measurements.json and OUT_DIR/frames/*.png, and a transcript on stdout.
// Exit 1 when a check fails.
'use strict';
const { spawn, execFileSync } = require('node:child_process');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { pathToFileURL } = require('node:url');
const { start } = require('./serve.js');

const [site, out] = process.argv.slice(2, 4).map((name) => path.resolve(name));
const browser = process.argv[4] || 'C:\\Program Files (x86)\\Microsoft\\Edge\\Application\\msedge.exe';
const frames = path.join(out, 'frames');
const API = 'api/departures.json';
const RUNS = 9;
const sleep = (ms) => new Promise((resolve) => setTimeout(resolve, ms));
const median = (all) => [...all].sort((a, b) => a - b)[all.length >> 1];
let failed = 0;

function check(name, got, want) {
  const ok = JSON.stringify(got) === JSON.stringify(want);
  if (!ok) failed++;
  console.log(`  ${ok ? 'ok  ' : 'FAIL'} ${name}: ${JSON.stringify(got)}${ok ? '' : ' wanted ' + JSON.stringify(want)}`);
}

async function until(what, test, ms = 20000) {
  for (const end = Date.now() + ms; Date.now() < end; await sleep(10)) {
    const value = await test();
    if (value) return value;
  }
  throw new Error(`waited in vain for ${what}`);
}

async function connect(port) {
  const { webSocketDebuggerUrl, Browser } = await until('the browser', async () => {
    try { return await (await fetch(`http://127.0.0.1:${port}/json/version`)).json(); } catch { return null; }
  });
  const socket = new WebSocket(webSocketDebuggerUrl);
  await new Promise((resolve, reject) => { socket.onopen = resolve; socket.onerror = reject; });
  const waiting = new Map();
  let next = 0;
  socket.onmessage = ({ data }) => {
    const { id, result, error } = JSON.parse(data);
    if (!waiting.has(id)) return;
    const { resolve, reject } = waiting.get(id);
    waiting.delete(id);
    if (error) reject(new Error(error.message)); else resolve(result);
  };
  return {
    version: Browser,
    close: () => socket.close(),
    send: (method, params = {}, sessionId = undefined) => new Promise((resolve, reject) => {
      waiting.set(++next, { resolve, reject });
      socket.send(JSON.stringify({ id: next, method, params, sessionId }));
    }),
  };
}

// Start the browser on PROFILE.
async function launch(profile) {
  const debugPort = 9300 + Math.floor(Math.random() * 500);
  const child = spawn(browser, ['--headless=new', `--remote-debugging-port=${debugPort}`, `--user-data-dir=${profile}`,
    '--no-first-run', '--no-default-browser-check', '--window-size=760,700', 'about:blank'], { stdio: 'ignore' });
  const cdp = await connect(debugPort);
  // The launcher's children outlive it: stop the tree this script started.
  const kill = () => { try { execFileSync('taskkill', ['/pid', String(child.pid), '/T', '/F'], { stdio: 'ignore' }); } catch { child.kill(); } };
  const quit = async () => {
    const gone = new Promise((resolve) => { child.on('exit', resolve); });
    await cdp.send('Browser.close').catch(() => {});
    cdp.close();
    await Promise.race([gone, sleep(5000)]);
    kill();
  };
  return { cdp, quit };
}

let frame = 0;

// A tab with the application at URL; CONTEXT is a browser context of its own, or undefined.
async function openTab(cdp, url, context) {
  const { targetId } = await cdp.send('Target.createTarget', { url: 'about:blank', browserContextId: context });
  const { sessionId } = await cdp.send('Target.attachToTarget', { targetId, flatten: true });
  const send = (method, params) => cdp.send(method, params, sessionId);
  await send('Page.enable');
  const evaluate = async (expression) => {
    const { result, exceptionDetails } = await send('Runtime.evaluate', { expression, awaitPromise: true, returnByValue: true });
    if (exceptionDetails) throw new Error(exceptionDetails.exception?.description ?? exceptionDetails.text);
    return result.value;
  };
  const settled = (what, expression) => until(what, async () => { try { return await evaluate(expression); } catch { return false; } });
  const text = (key) => evaluate(`(() => { const e = ${key}; return e && !e.hidden ? e.textContent : null; })()`);
  const tab = {
    evaluate, send, settled,
    board: () => settled('a board', '!window.leaving && window.results && window.results.boardMs !== null'),
    go: async (to) => { await evaluate('window.leaving = true'); await send('Page.navigate', { url: to }); await tab.board(); },
    reload: async () => { await evaluate('window.leaving = true'); await send('Page.reload'); await tab.board(); },
    // Press Refresh and wait until the button has been busy and is not any more.
    refresh: () => evaluate(`new Promise((resolve) => {
      const button = document.querySelector('#app .ui-button');
      let asked = false;
      new MutationObserver((changes, observer) => {
        if (button.disabled) asked = true;
        else if (asked) { observer.disconnect(); setTimeout(resolve, 0); }
      }).observe(button, { attributes: true });
      button.click();
    })`),
    close: () => cdp.send('Target.closeTarget', { targetId }),
    edition: async () => (await text("document.querySelector('#app .ui-text')")).replace(/,.*/, ''),
    origin: () => text("document.querySelectorAll('#app .ui-body > .ui-text')[1]"),
    failure: () => text("document.querySelector('#app .ui-code-block')"),
    unsaved: () => text("document.querySelectorAll('#app .ui-code-block')[1]"),
    id: (id) => text(`document.getElementById('${id}')`),
    rows: () => evaluate("document.querySelectorAll('#app .ui-item-list > .ui-stack').length"),
    results: () => evaluate('window.results'),
    // COUNT frames for the video, with a caption that is not part of the page.
    shoot: async (count, caption) => {
      await evaluate(`(() => {
        let bar = document.getElementById('caption');
        if (!bar) {
          bar = document.createElement('div');
          bar.id = 'caption';
          bar.style = 'position:fixed;left:0;right:0;bottom:0;padding:.6rem 1rem;background:#1b1f24;color:#fff;text-align:center';
          document.body.append(bar);
        }
        bar.textContent = ${JSON.stringify(caption)};
      })()`);
      const { data } = await send('Page.captureScreenshot', { format: 'png' });
      for (let i = 0; i < count; i++) fs.writeFileSync(path.join(frames, `f${String(frame++).padStart(4, '0')}.png`), Buffer.from(data, 'base64'));
    },
  };
  if (url) await tab.go(url);
  return tab;
}

const names = (log, status) => [...new Set(log.filter((r) => r.status === status).map((r) => r.name))].sort();
const asked = (log) => log.filter((r) => r.name === API).length;
const times = (all) => ({
  firstTreeMs: Math.round(median(all.map((r) => r.firstTreeMs))),
  boardMs: Math.round(median(all.map((r) => r.boardMs))),
});

// A copy of the site as another build: another title, another build id in sw.js.
function anotherBuild() {
  const copy = `${site}-next`;
  for (const directory of [copy, `${copy}.packed`]) fs.rmSync(directory, { recursive: true, force: true });
  fs.cpSync(site, copy, { recursive: true });
  const change = (name, from, to) => {
    const file = path.join(copy, name);
    const before = fs.readFileSync(file, 'utf8');
    if (!before.includes(from)) throw new Error(`${name} has no ${from}`);
    fs.writeFileSync(file, before.replace(from, to));
  };
  change('index.html', '<title>Departures</title>', '<title>Departures, next build</title>');
  change('sw.js', 'const CACHE = `${PREFIX}', 'const CACHE = `${PREFIX}next-');
  return copy;
}

(async () => {
  fs.rmSync(frames, { recursive: true, force: true });
  fs.mkdirSync(frames, { recursive: true });
  const profile = fs.mkdtempSync(path.join(os.tmpdir(), 'web-worker-pwa-'));
  const next = anotherBuild();
  const result = {};
  let server = await start(site, 0);
  const url = `http://127.0.0.1:${server.port}/`;
  let { cdp, quit } = await launch(profile);
  try {
    result.browser = cdp.version;
    console.log(`  ${result.browser}, a new profile`);

    console.log('opened as a file');
    let tab = await openTab(cdp);
    await tab.send('Page.navigate', { url: pathToFileURL(path.join(site, 'index.html')).href });
    await tab.settled('the notice', "!document.getElementById('notice').hidden");
    const shown = await tab.id('notice');
    check('the page says what to do', [shown.includes('opened as a file'), shown.includes('node web/serve.js work/out/site 8495')], [true, true]);

    console.log('1. the first visit');
    await tab.go(url);
    check('a board from the server, stored', [await tab.edition(), await tab.rows(), await tab.origin()],
          ['Edition 1', 5, 'Fetched from the server and stored in this browser.']);
    await tab.shoot(16, 'The first visit');
    await tab.evaluate('navigator.serviceWorker.ready.then(() => true)');
    check('requests that failed', names(server.log, 404), []);
    const sent = server.log.filter((r) => r.status === 200);
    result.download = { files: names(sent, 200).length, bytes: sent.reduce((sum, r) => sum + r.bytes, 0) };
    const twice = sent.map((r) => r.name).filter((name, i, all) => all.indexOf(name) !== i);
    check('sent twice, once for each of its addresses, / and /index.html', twice, ['index.html']);
    result.cached = await tab.evaluate(`caches.keys().then((names) => Promise.all(names.map((name) => caches.open(name).then((c) => c.keys())))).then((all) => all.flat().map((r) => new URL(r.url).pathname).sort())`);
    console.log(`  in the service worker's cache: ${result.cached.join(' ')}`);
    check('the board is not in it', result.cached.includes(`/${API}`), false);
    const { installabilityErrors } = await tab.send('Page.getInstallabilityErrors');
    check('what the browser has against installing it', installabilityErrors.map((e) => e.errorId), []);
    await tab.refresh();
    check('Refresh', [await tab.edition(), await tab.failure()], ['Edition 2', null]);
    await tab.shoot(14, 'Refresh asks the server again');

    console.log('2. a reload');
    let before = server.log.length;
    await tab.reload();
    await sleep(500);
    check('the stored copy', [await tab.edition(), await tab.rows(), await tab.origin()], ['Edition 2', 5, 'This is the copy stored in this browser.']);
    check('requests for the board', asked(server.log.slice(before)), 0);
    check('files sent by the server', names(server.log.slice(before), 200), []);
    await tab.shoot(18, 'The page is reloaded: the stored copy, and no request');
    await tab.refresh();
    check('Refresh', [await tab.edition(), await tab.origin()], ['Edition 3', 'Fetched from the server and stored in this browser.']);
    await tab.shoot(14, 'Refresh');

    console.log('3. the browser is closed, the server is stopped, the browser starts again');
    await quit();
    await server.stop();
    ({ cdp, quit } = await launch(profile));
    tab = await openTab(cdp, url);
    check('the stored copy', [await tab.edition(), await tab.rows(), await tab.origin()], ['Edition 3', 5, 'This is the copy stored in this browser.']);
    await tab.shoot(18, 'The server is stopped, the browser was closed and started again');
    await tab.refresh();
    const failure = await tab.failure();
    console.log(`  Refresh: ${failure}`);
    check('the condition, and the board is still there', [failure.split(':')[0], await tab.edition(), await tab.rows()], ['HTTP-CONNECTION-ERROR', 'Edition 3', 5]);
    await tab.shoot(24, 'Refresh with the server stopped');
    const offline = [];
    for (let i = 0; i < RUNS; i++) { await tab.reload(); offline.push(await tab.results()); }

    console.log('4. the server is back');
    server = await start(site, server.port);
    await tab.refresh();
    check('Refresh', [await tab.edition(), await tab.failure()], ['Edition 4', null]);
    await tab.shoot(16, 'The server is back: Refresh');
    const second = await openTab(cdp, url);
    check('a second tab has no storage and says so', [await second.edition(), await second.origin(), await second.unsaved()],
          ['Edition 5', 'Fetched from the server, but not stored.', 'There is no persistent storage: another tab or worker has the storage open']);
    await second.close();
    const online = [];
    for (let i = 0; i < RUNS; i++) { await tab.reload(); online.push(await tab.results()); }

    console.log('5. the server has a new build');
    await server.stop();
    server = await start(next, server.port);
    await tab.reload();
    await tab.settled('the new version', "!document.getElementById('update').hidden");
    check('this visit has the old one, and is told', [await tab.evaluate('document.title'), await tab.id('update')],
          ['Departures', 'A new version is ready. It starts when all tabs and windows of this application have been closed.']);
    await tab.reload();
    check('a reload is not enough', await tab.evaluate('document.title'), 'Departures');
    const blank = await cdp.send('Target.createTarget', { url: 'about:blank' });
    await tab.close();
    await sleep(500);
    tab = await openTab(cdp, url);
    check('closed and opened again: the new one, with the stored board', [await tab.evaluate('document.title'), await tab.edition()], ['Departures, next build', 'Edition 4']);
    check('caches', (await tab.evaluate('caches.keys()')).map((name) => name.includes('next-')), [true]);
    await tab.close();
    await cdp.send('Target.closeTarget', blank);

    // Each in a context of its own: no cache, no storage, no service worker.
    const first = [];
    await server.stop();
    server = await start(site, server.port);
    for (let i = 0; i < RUNS; i++) {
      const { browserContextId } = await cdp.send('Target.createBrowserContext');
      const visit = await openTab(cdp, url, browserContextId);
      first.push(await visit.results());
      await cdp.send('Target.disposeBrowserContext', { browserContextId });
    }
    result.firstVisit = times(first);
    result.reload = times(online);
    result.serverStopped = times(offline);
    result.memoryMiB = first[0].memoryMiB;
    console.log(`measured (medians of ${RUNS}, ms after the page started)`);
    for (const [name, key] of [['first visit', 'firstVisit'], ['reload, server running', 'reload'], ['server stopped', 'serverStopped']]) {
      console.log(`  ${name}: first answer of Lisp ${result[key].firstTreeMs}, the board ${result[key].boardMs}`);
    }
    console.log(`  download ${result.download.bytes} bytes in ${result.download.files} files, WebAssembly memory ${result.memoryMiB} MiB`);
    result.frames = frame;
  } finally {
    await quit();
    await server.stop();
    fs.rmSync(next, { recursive: true, force: true });
    await until('the browser to leave its profile', () => {
      try { fs.rmSync(profile, { recursive: true, force: true }); return true; } catch { return false; }
    });
  }
  fs.writeFileSync(path.join(out, 'measurements.json'), JSON.stringify(result, null, 2) + '\n');
  console.log(failed ? `${failed} FAILED` : 'all passed');
  process.exit(failed ? 1 : 0);
})().catch((error) => { console.error('FAILED', error); process.exit(1); });
