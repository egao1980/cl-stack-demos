// Drive the page in a headless browser: check what it shows, measure it, take the frames
// of the video.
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
const sleep = (ms) => new Promise((resolve) => setTimeout(resolve, ms));
let failed = 0;

function check(name, got, want) {
  const ok = JSON.stringify(got) === JSON.stringify(want);
  if (!ok) failed++;
  console.log(`  ${ok ? 'ok  ' : 'FAIL'} ${name}: ${JSON.stringify(got)}${ok ? '' : ' wanted ' + JSON.stringify(want)}`);
}

async function until(what, test, ms = 15000) {
  for (const end = Date.now() + ms; Date.now() < end; await sleep(20)) {
    const value = await test();
    if (value) return value;
  }
  throw new Error(`waited in vain for ${what}`);
}

async function connect(port) {
  const target = await until('the browser', async () => {
    try {
      return (await (await fetch(`http://127.0.0.1:${port}/json`)).json()).find((t) => t.type === 'page');
    } catch { return null; }
  });
  const socket = new WebSocket(target.webSocketDebuggerUrl);
  await new Promise((resolve, reject) => { socket.onopen = resolve; socket.onerror = reject; });
  const waiting = new Map();
  let next = 1;
  socket.onmessage = ({ data }) => {
    const { id, result, error } = JSON.parse(data);
    if (!id) return;
    const { resolve, reject } = waiting.get(id);
    waiting.delete(id);
    if (error) reject(new Error(error.message)); else resolve(result);
  };
  return {
    close: () => socket.close(),
    send: (method, params = {}) => new Promise((resolve, reject) => {
      waiting.set(next, { resolve, reject });
      socket.send(JSON.stringify({ id: next++, method, params }));
    }),
  };
}

(async () => {
  fs.rmSync(frames, { recursive: true, force: true });
  fs.mkdirSync(frames, { recursive: true });
  const server = await start(site, 8492);
  const profile = fs.mkdtempSync(path.join(os.tmpdir(), 'http-fetch-'));
  const debugPort = 9300 + Math.floor(Math.random() * 500);
  const child = spawn(browser, ['--headless=new', `--remote-debugging-port=${debugPort}`, `--user-data-dir=${profile}`,
    '--no-first-run', '--no-default-browser-check', '--window-size=900,760', 'about:blank'], { stdio: 'ignore' });
  const result = {};
  try {
    const cdp = await connect(debugPort);
    await cdp.send('Page.enable');
    result.browser = (await cdp.send('Browser.getVersion')).product;
    console.log(`  ${result.browser}`);
    const evaluate = async (expression) => {
      const { result: value, exceptionDetails } = await cdp.send('Runtime.evaluate', { expression, awaitPromise: true, returnByValue: true });
      if (exceptionDetails) throw new Error(exceptionDetails.exception?.description ?? exceptionDetails.text);
      return value.value;
    };
    let frame = 0; // the video has 8 a second
    const shoot = async (count = 1) => {
      const { data } = await cdp.send('Page.captureScreenshot', { format: 'png' });
      for (let i = 0; i < count; i++) {
        fs.writeFileSync(path.join(frames, `f${String(frame++).padStart(4, '0')}.png`), Buffer.from(data, 'base64'));
      }
    };
    const film = async (ms) => {
      for (const end = Date.now() + ms; Date.now() < end;) {
        const next = Date.now() + 125;
        await shoot();
        await sleep(Math.max(0, next - Date.now()));
      }
    };
    // Press a button and wait for Lisp's answer.
    const press = async (op) => {
      await evaluate(`delete window.results.answers['${op}']; document.querySelector('button[data-op=${op}]').click()`);
      return until(`the answer of ${op}`, () => evaluate(`window.results.answers['${op}']`));
    };
    const shown = () => evaluate('window.results.shown');

    console.log('opened as a file');
    await cdp.send('Page.navigate', { url: pathToFileURL(path.join(site, 'index.html')).href });
    const text = await until('the notice', () => evaluate("document.readyState === 'complete' && !document.getElementById('notice').hidden && document.getElementById('notice').textContent"));
    check('the page says what to do', [text.includes('opened as a file'), text.includes('serve.js work/out/site 8490')], [true, true]);

    console.log('opened over HTTP');
    await cdp.send('Page.navigate', { url: `http://127.0.0.1:${server.port}/` });
    await until('the image', () => evaluate('window.results?.ready'));
    check('files that failed', server.log.filter((r) => r.status !== 200), []);
    await shoot(12);

    const forecast = await press('forecast');
    check('a value of the JSON document', forecast.value, 'Lisbon tomorrow: 19 \u00b0C, clear');
    await shoot(14);

    const download = await press('download');
    console.log(`       ${download.value}`);
    check('a binary body: its size and its octets',
      [download.value.startsWith('8388608 octets in '), download.value.endsWith('as the server sent them')], [true, true]);
    await shoot(14);

    const asked = await press('departures');
    check('the stream: the operation answered at once', [asked.value, (await shown()).length < 3], ['asked', true]);
    const arrivals = evaluate(`(async () => {
      const times = [];
      const began = performance.now();
      let seen = 0;
      while (!window.results.shown.includes('end of the response')) {
        if (window.results.shown.length > seen) { seen = window.results.shown.length; times.push(Math.round(performance.now() - began)); }
        await new Promise((next) => setTimeout(next, 5));
      }
      return times;
    })()`);
    await film(4300);
    const times = await arrivals;
    const lines = await shown();
    check('the stream: its lines', lines, ['status 200', '10:05 Porto, platform 2', '10:20 Faro, platform 7',
      '10:35 \u00c9vora, platform 1', '10:50 Coimbra, platform 4', '11:05 Braga, platform 2', 'end of the response']);
    check('the stream: they came one after another', times.length >= 4 && times.at(-1) > 2000, true);
    await shoot(6);

    await press('departures');
    await film(1100);
    check('cancel', (await press('stop')).value, 'canceled');
    const last = (await shown()).at(-1);
    check('cancel: the reader gets the condition', last.startsWith('HTTP-CANCELED'), true);
    const count = (await shown()).length;
    await film(1200);
    check('cancel: nothing comes after it', (await shown()).length, count);

    const refused = await press('other-server');
    console.log(`       ${refused.value}`);
    check('another server: http-connection-error that names CORS',
      [refused.value.startsWith('HTTP-CONNECTION-ERROR'), refused.value.includes('CORS')], [true, true]);
    await shoot(16);
    const host = await press('own-host');
    console.log(`       ${host.value}`);
    check('the Host header: unsupported-operation', host.value.startsWith('UNSUPPORTED-OPERATION'), true);
    await shoot(20);

    // One small request, page to Lisp to server and back, and the same fetch from the page alone.
    const costs = await evaluate(`(async () => {
      const median = (values) => values.sort((a, b) => a - b)[values.length >> 1];
      const lisp = [], page = [];
      for (let i = 0; i < 50; i++) lisp.push(await call('forecast'));
      for (let i = 0; i < 50; i++) {
        const began = performance.now();
        await (await fetch('/api/forecast.json')).json();
        page.push(performance.now() - began);
      }
      const downloads = [], pageDownloads = [];
      for (let i = 0; i < 7; i++) downloads.push(Number(/in (\\d+) ms/.exec((await call('download')).value)[1]));
      for (let i = 0; i < 7; i++) {
        const began = performance.now();
        await (await fetch('/api/map.bin')).arrayBuffer();
        pageDownloads.push(performance.now() - began);
      }
      return { roundTrip: median(lisp.map((a) => a.roundTripMs)), inLisp: median(lisp.map((a) => a.lispMs)), page: median(page),
               download: median(downloads), pageDownload: median(pageDownloads) };
    })()`);
    const files = [...new Map(server.log.map((r) => [r.name, r])).values()];
    Object.assign(result, {
      downloadBytes: files.reduce((sum, r) => sum + r.bytes, 0),
      files: files.map(({ name, raw, bytes }) => ({ name, raw, sent: bytes })),
      requestThroughLispMedianMs: Number(costs.roundTrip.toFixed(1)),
      requestInWorkerMedianMs: Number(costs.inLisp.toFixed(1)),
      sameFetchFromThePageMedianMs: Number(costs.page.toFixed(1)),
      binaryDownload: { bytes: 8 * 2 ** 20, inLispMedianMs: costs.download, fromThePageMedianMs: Number(costs.pageDownload.toFixed(1)) },
      frames: frame,
    });
    console.log('measured');
    console.log(`  download ${result.downloadBytes} bytes in ${files.length} files`);
    console.log(`  one small request, page to Lisp to server and back: ${result.requestThroughLispMedianMs} ms, ` +
      `${result.requestInWorkerMedianMs} ms of it in the worker; the same fetch from the page ${result.sameFetchFromThePageMedianMs} ms (medians of 50)`);
    console.log(`  8 MiB of octets into a Lisp vector: ${costs.download} ms; the same fetch from the page ` +
      `${result.binaryDownload.fromThePageMedianMs} ms (medians of 7)`);
    cdp.close();
  } finally {
    // The launcher's children outlive it: stop the tree this script started.
    try { execFileSync('taskkill', ['/pid', String(child.pid), '/T', '/F'], { stdio: 'ignore' }); } catch { child.kill(); }
    server.close();
    await sleep(500);
    try { fs.rmSync(profile, { recursive: true, force: true }); } catch { /* the browser is still exiting */ }
  }
  fs.writeFileSync(path.join(out, 'measurements.json'), JSON.stringify(result, null, 2) + '\n');
  console.log(failed ? `${failed} FAILED` : 'all passed');
  process.exit(failed ? 1 : 0);
})().catch((error) => { console.error('FAILED', error); process.exit(1); });
