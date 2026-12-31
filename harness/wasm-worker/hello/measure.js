// Drive the hello-world in a headless browser and measure it.
//   node --experimental-websocket measure.js SITE_DIR OUT_DIR [BROWSER_EXE]
// Starts the static server, starts the browser with a fresh profile and the
// DevTools protocol, then:
//   cold  first load, nothing cached (runtime, world and page from the server)
//   warm  reload, everything from the service worker's cache
//   offline  the server is stopped and the page is loaded again
// and makes a few more calls. Writes OUT_DIR/measurements.json, a transcript on
// stdout, and PNG frames in OUT_DIR/frames for the video.
const { spawn } = require('child_process');
const fs = require('fs');
const os = require('os');
const path = require('path');
const { start } = require('./serve.js');

const site = path.resolve(process.argv[2]);
const out = path.resolve(process.argv[3]);
const world = process.argv[4] || 'app.mir';
const browser = process.argv[5] || process.env.BROWSER_EXE || 'C:\\Program Files (x86)\\Microsoft\\Edge\\Application\\msedge.exe';
const REQUESTS = world.includes('json')
  ? ['{"op": "sum", "numbers": [1, 2.5, 1e3]}', '{"op": "echo", "value": {"nested": [true, null, "π"]}}',
     '{"op": "page"}', '{"op": "nope"}', '{"op": ', '{"op": "hello", "name": "the same world"}']
  : ['(reduce #\'+ (loop for i below 100000 collect i))',
     '(let ((table (make-hash-table :test (quote equal)))) (setf (gethash "answer" table) (* 6 7)) (gethash "answer" table))',
     '(car 1)', '(page-url)', '(hello "the same world")'];
const CHEAP = world.includes('json') ? '{"op": "echo", "value": 1}' : '(+ 1 2)';
const tag = world.replace(/\.mir$/, '');
const sleep = (ms) => new Promise((resolve) => setTimeout(resolve, ms));

async function devtools(port) {
  for (let i = 0; i < 100; i++) {
    try {
      const targets = await (await fetch(`http://127.0.0.1:${port}/json`)).json();
      const page = targets.find((t) => t.type === 'page');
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
        const { resolve, reject } = waiting.get(message.id);
        waiting.delete(message.id);
        if (message.error) reject(new Error(message.error.message)); else resolve(message.result);
      }
    };
    socket.onerror = reject;
    socket.onopen = () => resolve({
      send: (method, params = {}) => new Promise((resolve, reject) => {
        const id = next++;
        waiting.set(id, { resolve, reject });
        setTimeout(() => reject(new Error(method + ' ' + JSON.stringify(params).slice(0, 120) + ': no answer in 30 s')), 30000).unref();
        socket.send(JSON.stringify({ id, method, params }));
      }),
      close: () => socket.close(),
    });
  });
}

(async () => {
  fs.mkdirSync(path.join(out, 'frames-' + tag), { recursive: true });
  for (const f of fs.readdirSync(path.join(out, 'frames-' + tag))) fs.unlinkSync(path.join(out, 'frames-' + tag, f));
  const { server, log, port } = await start(site, 0);
  const profile = fs.mkdtempSync(path.join(os.tmpdir(), 'wasm-spike-0c5e-'));
  const debugPort = 9300 + Math.floor(Math.random() * 500);
  const child = spawn(browser, [
    '--headless=new', `--remote-debugging-port=${debugPort}`, `--user-data-dir=${profile}`,
    '--no-first-run', '--no-default-browser-check', '--window-size=900,640', 'about:blank',
  ], { stdio: 'ignore' });
  const result = { browser: path.basename(browser), world, url: `http://127.0.0.1:${port}/` + (world === 'app.mir' ? '' : '?world=' + world) };
  let frame = 0;
  try {
    const cdp = await session(await devtools(debugPort));
    await cdp.send('Page.enable');
    await cdp.send('Runtime.enable');
    result.userAgent = (await cdp.send('Browser.getVersion')).product;
    const evaluate = async (expression) => {
      const r = await cdp.send('Runtime.evaluate', { expression, awaitPromise: true, returnByValue: true });
      if (r.exceptionDetails) throw new Error(r.exceptionDetails.text + ' ' + JSON.stringify(r.exceptionDetails.exception));
      return r.result.value;
    };
    const shot = async (count = 1) => {
      const { data } = await cdp.send('Page.captureScreenshot', { format: 'png' });
      for (let i = 0; i < count; i++) {
        fs.writeFileSync(path.join(out, 'frames-' + tag, `f${String(frame++).padStart(4, '0')}.png`), Buffer.from(data, 'base64'));
      }
    };
    const answered = async (n) => {
      for (let i = 0; i < 600; i++) {
        if (await evaluate('document.title').catch(() => '') === `answered ${n}`) return;
        await sleep(25);
      }
      throw new Error(`no answer ${n} within 15 s`);
    };
    const load = async (label) => {
      const before = log.length;
      await cdp.send('Page.navigate', { url: result.url });
      await answered(1);
      const page = await evaluate('window.results');
      const requests = log.slice(before);
      result[label] = {
        firstAnswerMs: Math.round(page.firstAnswerMs),
        runtimeReadyMs: Math.round(page.boot.runtimeMs),
        worldFetchedMs: Math.round(page.boot.fetchMs),
        worldBootedMs: Math.round(page.boot.bootMs),
        firstCallLispMs: +page.calls[0].lispMs.toFixed(1),
        worldBytes: page.boot.worldBytes,
        wasmMemoryMiB: page.memoryMiB,
        controlledByServiceWorker: page.serviceWorker,
        requestsToServer: requests.length,
        bytesFromServer: requests.reduce((sum, r) => sum + r.bytes, 0),
        answer: page.calls[0].value,
      };
      console.log(`${label}: first answer after ${result[label].firstAnswerMs} ms; ${requests.length} requests, ${result[label].bytesFromServer} bytes from the server`);
      console.log(`  ${page.calls[0].form} => ${page.calls[0].value}`);
      return requests;
    };

    await shot(4);
    const coldRequests = await load('cold');
    // One entry per file: the service worker fetches each a second time to fill its cache.
    result.transfer = [...new Map(coldRequests.filter((r) => r.status === 200).map((r) => [r.name, { name: r.name, raw: r.raw, sent: r.bytes }])).values()];
    await shot(12);
    await evaluate('navigator.serviceWorker.ready.then(() => true)');
    await sleep(500); // let the service worker finish filling its cache

    // More calls on the loaded world, typed into the page as a user would.
    result.calls = [];
    const forms = REQUESTS;
    let n = 1;
    for (const form of forms) {
      await evaluate(`document.getElementById('form').value = ''`);
      for (let i = 0; i < form.length; i += 6) {
        await evaluate(`document.getElementById('form').value = ${JSON.stringify(form.slice(0, i + 6))}`);
        await shot();
      }
      await evaluate(`document.getElementById('call').requestSubmit()`);
      await answered(++n);
      const call = await evaluate(`window.results.calls[${n - 1}]`);
      result.calls.push({ form, value: call.value, lispMs: +call.lispMs.toFixed(2), roundTripMs: +call.roundTripMs.toFixed(2) });
      console.log(`call: ${form}\n  => ${call.value}  (${call.lispMs.toFixed(2)} ms in Lisp, ${call.roundTripMs.toFixed(2)} ms round trip)`);
      await shot(10);
    }
    result.wasmMemoryAfterCallsMiB = await evaluate('window.results.memoryMiB');

    // 50 round trips for the per-call cost.
    const many = await evaluate(`(async () => { const t = []; for (let i = 0; i < 50; i++) { const a = await call(${JSON.stringify(CHEAP)}); t.push(a.roundTripMs); } t.sort((x, y) => x - y); return { median: t[25], max: t[49] }; })()`);
    result.roundTrip50 = { request: CHEAP, medianMs: +many.median.toFixed(3), maxMs: +many.max.toFixed(3) };
    console.log(`50 calls of ${CHEAP}: median ${many.median.toFixed(3)} ms, max ${many.max.toFixed(3)} ms round trip`);

    await load('warm');
    await shot(12);

    await new Promise((resolve) => { server.closeAllConnections(); server.close(resolve); });
    await load('offline');
    await shot(16);
    cdp.close();
  } finally {
    // The launcher's children outlive it: stop the whole tree it started.
    try { require('child_process').execFileSync('taskkill', ['/pid', String(child.pid), '/T', '/F'], { stdio: 'ignore' }); } catch (error) { child.kill(); }
    server.close();
    await sleep(500);
    try { fs.rmSync(profile, { recursive: true, force: true }); } catch (error) { /* browser still exiting */ }
  }
  result.frames = frame;
  fs.writeFileSync(path.join(out, 'measurements-' + tag + '.json'), JSON.stringify(result, null, 2).replace(/127\.0\.0\.1:\d+/, '127.0.0.1:<port>'));
  console.log(`measurements: ${path.join(out, 'measurements-' + tag + '.json')}; ${frame} frames`);
  process.exit(0);
})().catch((error) => { console.error('FAILED', error); process.exit(1); });
