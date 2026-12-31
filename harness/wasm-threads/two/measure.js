// Run the two-image page in a headless browser and collect what it measured.
//   node --experimental-websocket measure.js SITE_DIR OUT_DIR [BROWSER_EXE]
// Three runs: the stock VM from a plain static server (what GitHub Pages is),
// the pthreads VM from the same plain server (expected to fail: no
// SharedArrayBuffer), and the pthreads VM from a server that sends the
// cross-origin isolation headers. Writes OUT_DIR/measurements.json and a
// transcript on stdout.
const { spawn, execFileSync } = require('child_process');
const fs = require('fs');
const os = require('os');
const path = require('path');
const { start: serve } = require('./serve.js');

const site = path.resolve(process.argv[2]);
const out = path.resolve(process.argv[3]);
const browser = process.argv[4] || process.env.BROWSER_EXE || 'C:\\Program Files (x86)\\Microsoft\\Edge\\Application\\msedge.exe';
const sleep = (ms) => new Promise((resolve) => setTimeout(resolve, ms));

async function devtools(port) {
  for (let i = 0; i < 100; i++) {
    try {
      const page = (await (await fetch(`http://127.0.0.1:${port}/json`)).json()).find((t) => t.type === 'page');
      if (page) return page.webSocketDebuggerUrl;
    } catch (error) { /* not up yet */ }
    await sleep(100);
  }
  throw new Error('browser did not open its DevTools port');
}

function session(url) {
  return new Promise((resolve, reject) => {
    const socket = new WebSocket(url);
    const waiting = new Map();
    let next = 1;
    socket.onmessage = (event) => {
      const message = JSON.parse(event.data);
      if (message.id && waiting.has(message.id)) {
        const entry = waiting.get(message.id);
        waiting.delete(message.id);
        if (message.error) entry.reject(new Error(message.error.message)); else entry.resolve(message.result);
      }
    };
    socket.onerror = reject;
    socket.onopen = () => resolve({
      send: (method, params = {}) => new Promise((resolve, reject) => {
        const id = next++;
        waiting.set(id, { resolve, reject });
        socket.send(JSON.stringify({ id, method, params }));
      }),
      close: () => socket.close(),
    });
  });
}

(async () => {
  fs.mkdirSync(out, { recursive: true });
  const profile = fs.mkdtempSync(path.join(os.tmpdir(), 'wasm-threads-c41a-'));
  const debugPort = 9800 + Math.floor(Math.random() * 150);
  const child = spawn(browser, ['--headless=new', `--remote-debugging-port=${debugPort}`, `--user-data-dir=${profile}`,
    '--no-first-run', '--no-default-browser-check', 'about:blank'], { stdio: 'ignore' });
  const results = { browser: path.basename(browser), runs: [] };
  const servers = [];
  try {
    const cdp = await session(await devtools(debugPort));
    await cdp.send('Page.enable');
    await cdp.send('Runtime.enable');
    results.userAgent = (await cdp.send('Browser.getVersion')).product;
    const evaluate = async (expression) => {
      const r = await cdp.send('Runtime.evaluate', { expression, awaitPromise: true, returnByValue: true });
      if (r.exceptionDetails) throw new Error(r.exceptionDetails.text + ' ' + JSON.stringify(r.exceptionDetails.exception));
      return r.result.value;
    };
    for (const [label, isolate, vm] of [
      ['stock VM, plain static server', false, 'miser.js'],
      ['pthreads VM, plain static server', false, 'miser-pthread.js'],
      ['pthreads VM, server sends COOP and COEP', true, 'miser-pthread.js'],
    ]) {
      const server = await serve(site, 0, isolate);
      servers.push(server);
      await cdp.send('Page.navigate', { url: `http://127.0.0.1:${server.address().port}/?vm=${vm}` });
      let result = null;
      for (let i = 0; i < 240 && !result; i++) {
        await sleep(250);
        if (await evaluate('document.title').catch(() => '') === 'done') result = await evaluate('window.results');
      }
      results.runs.push({ label, headers: isolate ? 'COOP same-origin, COEP require-corp' : 'none', result: result || { failed: 'no result within 60 s' } });
      console.log(`-- ${label}`);
      console.log(JSON.stringify(result || { failed: 'no result within 60 s' }, null, 2));
    }
    cdp.close();
  } finally {
    // The launcher's children outlive it: stop the tree this script started, by its process id.
    try { execFileSync('taskkill', ['/pid', String(child.pid), '/T', '/F'], { stdio: 'ignore' }); } catch (error) { child.kill(); }
    for (const server of servers) server.close();
    await sleep(500);
    try { fs.rmSync(profile, { recursive: true, force: true }); } catch (error) { /* browser still exiting */ }
  }
  fs.writeFileSync(path.join(out, 'measurements.json'), JSON.stringify(results, null, 2));
  process.exit(0);
})().catch((error) => { console.error('FAILED', error); process.exit(1); });
