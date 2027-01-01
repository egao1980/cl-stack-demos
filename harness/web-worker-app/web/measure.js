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
const { start } = require('../../wasm-worker/hello/serve.js');

const [site, out] = process.argv.slice(2, 4).map((name) => path.resolve(name));
const browser = process.argv[4] || (process.platform === 'darwin'
  ? '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome'
  : 'C:\\Program Files (x86)\\Microsoft\\Edge\\Application\\msedge.exe');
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
  const listeners = [];
  let next = 1;
  socket.onmessage = ({ data }) => {
    const message = JSON.parse(data);
    if (!message.id) { listeners.forEach((listener) => listener(message)); return; }
    const { resolve, reject } = waiting.get(message.id);
    waiting.delete(message.id);
    if (message.error) reject(new Error(message.error.message)); else resolve(message.result);
  };
  return {
    on: (listener) => listeners.push(listener),
    close: () => socket.close(),
    send: (method, params = {}, sessionId = undefined) => new Promise((resolve, reject) => {
      const id = next++;
      waiting.set(id, { resolve, reject });
      socket.send(JSON.stringify({ id, method, params, sessionId }));
    }),
  };
}

(async () => {
  fs.rmSync(frames, { recursive: true, force: true });
  fs.mkdirSync(frames, { recursive: true });
  const { server, log, port } = await start(site, 0);
  const profile = fs.mkdtempSync(path.join(os.tmpdir(), 'web-worker-app-'));
  const debugPort = 9300 + Math.floor(Math.random() * 500);
  const child = spawn(browser, ['--headless=new', `--remote-debugging-port=${debugPort}`, `--user-data-dir=${profile}`,
    '--no-first-run', '--use-mock-keychain', '--no-default-browser-check', '--window-size=900,860', 'about:blank'], { stdio: 'ignore' });
  const result = {};
  try {
    const cdp = await connect(debugPort);
    const consoleCalls = []; // what the worker wrote to the console
    cdp.on(({ method, params, sessionId }) => {
      if (method === 'Target.attachedToTarget') {
        cdp.send('Runtime.enable', {}, params.sessionId);
        cdp.send('Runtime.runIfWaitingForDebugger', {}, params.sessionId);
      } else if (method === 'Runtime.consoleAPICalled' && sessionId) {
        consoleCalls.push([params.type, params.args[0].value]);
      }
    });
    await cdp.send('Page.enable');
    await cdp.send('Runtime.enable');
    await cdp.send('Target.setAutoAttach', { autoAttach: true, waitForDebuggerOnStart: true, flatten: true });
    result.browser = (await cdp.send('Browser.getVersion')).product;
    console.log(`  ${result.browser}`);

    const evaluate = async (expression) => {
      const { result: value, exceptionDetails } = await cdp.send('Runtime.evaluate', { expression, awaitPromise: true, returnByValue: true });
      if (exceptionDetails) throw new Error(exceptionDetails.exception?.description ?? exceptionDetails.text);
      return value.value;
    };
    let frame = 0;
    const shoot = async (count = 1) => {
      const { data } = await cdp.send('Page.captureScreenshot', { format: 'png' });
      for (let i = 0; i < count; i++) {
        fs.writeFileSync(path.join(frames, `f${String(frame++).padStart(4, '0')}.png`), Buffer.from(data, 'base64'));
      }
    };
    const answers = (n) => until(`answer ${n}`, () => evaluate(`window.results.answers.length >= ${n}`));
    // Type into a field and press the button, as a user would.
    const use = async (op, field, text) => {
      for (let i = 1; i <= text.length; i += 2) {
        await evaluate(`document.querySelector('form[data-op=${op}] [name=${field}]').value = ${JSON.stringify(text.slice(0, i + 1))}`);
        await shoot();
      }
      const n = await evaluate('window.results.answers.length');
      await evaluate(`document.querySelector('form[data-op=${op}] button').click()`);
      await answers(n + 1);
      await shoot(12);
      return evaluate(`window.results.answers[${n}]`);
    };

    console.log('opened as a file');
    await cdp.send('Page.navigate', { url: pathToFileURL(path.join(site, 'index.html')).href });
    const shown = await until('the notice', () => evaluate("document.readyState === 'complete' && !document.getElementById('notice').hidden && document.getElementById('notice').textContent"));
    check('the page says what to do', [shown.includes('opened as a file'), shown.includes('serve.js work/out/site 8480')], [true, true]);

    console.log('opened over HTTP');
    await cdp.send('Page.navigate', { url: `http://127.0.0.1:${port}/` });
    await answers(1);
    await shoot(12);
    const first = await evaluate('window.results');
    const downloaded = [...new Map(log.filter((r) => r.status === 200).map((r) => [r.name, r])).values()];
    check('greet, with the greeting from the page\'s configuration', first.answers[0].value, 'Bonjour, the page!');
    check('octets cross the bridge, says Lisp', first.ready.octets, 'native');
    check('requests that failed', log.filter((r) => r.status !== 200).map((r) => r.name), []);

    const greeting = await use('greet', 'name', 'Ada');
    check('greet', greeting.value, 'Bonjour, Ada!');
    const title = await use('title', 'title', 'Shop (1)');
    check('title: Lisp asks JavaScript for the old one', title.value, 'Shop');
    check('title: and sets the new one', await evaluate('document.title'), 'Shop (1)');

    const fired = () => evaluate("window.results.records.filter((r) => r.msg === 'the tea is ready').length");
    const remind = await use('remind', 'text', 'the tea is ready');
    check('remind: answered at once', [remind.value, await fired()], ['set', 0]);
    for (let i = 0; i < 8; i++) { await shoot(); await sleep(100); }
    await until('the reminder', fired);
    check('remind: the timer came as a later message', await fired(), 1);
    await shoot(12);

    const order = await use('order', 'item', 'tea');
    check('order: a condition is an answer', [order.error.name, order.error.message], ['SIMPLE-ERROR', 'no stock for tea']);
    // Operations that wait. Each press is one click of a button, without waiting for answers.
    const press = (op) => evaluate(`document.querySelector('form[data-op=${op}] button').click()`);
    const pressed = async (...ops) => {
      const n = await evaluate('window.results.answers.length');
      for (const op of ops) { await press(op); await shoot(2); }
      while (await evaluate('window.results.answers.length') < n + ops.length) { await shoot(); await sleep(60); }
      await shoot(12);
      return evaluate(`window.results.answers.slice(${n})`);
    };
    const held = await pressed('price', 'greet');
    check('price waits for JavaScript, greet keeps its turn', held.map((a) => [a.value, a.late]),
      [['tea costs 3.50', true], ['Bonjour, Ada!', true]]);
    const passed = await pressed('stocktake', 'greet');
    check('stocktake is independent: greet passes it', passed.map((a) => [a.value, a.late]),
      [['Bonjour, Ada!', false], ['all counted', true]]);
    check('greet was answered while stocktake computed', passed[0].roundTripMs < 200, true);
    await evaluate("document.getElementById('priced').value = 'saffron'");
    const [unpriced] = await pressed('price');
    check('a failure can be late too', [unpriced.error.name, unpriced.late], ['JS-CALL-ERROR', true]);

    check('an operation nobody defined', await evaluate("call('refund', null).then((a) => a.error.name)"), 'UNKNOWN-OPERATION');
    check('text that is no message', await evaluate("send('not json').then((a) => a.error.name)"), 'BAD-MESSAGE');
    await sleep(100);
    await shoot(20);
    check('the worker\'s console', consoleCalls, [
      ['info', 'shop: title changed'], ['warning', 'shop: the tea is ready'],
      ['error', 'cl-stack-web-worker: Operation failed: no stock for tea'],
      ['error', `cl-stack-web-worker: Operation failed: ${unpriced.error.message}`],
      ['error', 'cl-stack-web-worker: Operation failed: There is no operation named "refund"'],
      ['error', 'cl-stack-web-worker: Operation failed: Not a message: "not json"'],
    ]);
    check('the same records on the page', await evaluate('window.results.records.map((r) => r.level)'), ['info', 'warn', 'error', 'error', 'error', 'error']);

    // Costs: 50 calls, and 20 timers of 0 ms from the page's message to the log record
    // that the timer's callback writes.
    const calls = await evaluate(`(async () => {
      const all = [];
      for (let i = 0; i < 50; i++) all.push(await call('greet', { name: 'x' }));
      const median = (key) => all.map((a) => a[key]).sort((x, y) => x - y)[25];
      return { roundTripMs: median('roundTripMs'), lispMs: median('lispMs') };
    })()`);
    const timers = await evaluate(`(async () => {
      const times = [];
      for (let i = 0; i < 20; i++) {
        const before = window.results.records.length;
        const began = performance.now();
        await call('remind', { text: 'timer', seconds: 0 });
        while (window.results.records.length === before) await new Promise((next) => setTimeout(next, 0));
        times.push(window.results.records[before].at - began);
      }
      return times.sort((x, y) => x - y)[10];
    })()`);
    // What a wait costs: 20 clicks' worth of calls while stocktake computes for two seconds.
    const beside = await evaluate(`(async () => {
      const counting = call('stocktake', 2);
      const times = [];
      for (let i = 0; i < 20; i++) times.push((await call('greet', { name: 'x' })).roundTripMs);
      await counting;
      return times.sort((x, y) => x - y)[10];
    })()`);
    const round = (value, digits = 0) => Number(value.toFixed(digits));
    Object.assign(result, {
      downloadBytes: downloaded.reduce((sum, r) => sum + r.bytes, 0),
      files: downloaded.map(({ name, raw, bytes }) => ({ name, raw, sent: bytes })),
      firstAnswerMs: round(first.firstAnswerMs),
      ofIt: { loadMs: round(first.ready.loadMs), bootMs: round(first.ready.bootMs), startAppMs: round(first.ready.startMs) },
      wasmMemoryMiB: round(await evaluate('window.results.memoryMiB'), 1),
      callMedianMs: round(calls.roundTripMs, 2),
      callInLispMedianMs: round(calls.lispMs, 2),
      timerRoundTripMedianMs: round(timers, 2),
      callBesideComputationMedianMs: round(beside, 2),
      frames: frame,
    });
    console.log('measured');
    console.log(`  download ${result.downloadBytes} bytes in ${result.files.length} files; first answer ${result.firstAnswerMs} ms ` +
      `(load ${result.ofIt.loadMs}, boot ${result.ofIt.bootMs}, start-app ${result.ofIt.startAppMs})`);
    console.log(`  WebAssembly memory ${result.wasmMemoryMiB} MiB`);
    console.log(`  one call ${result.callMedianMs} ms, ${result.callInLispMedianMs} ms of it in Lisp (median of 50)`);
    console.log(`  one timer of 0 ms, from the page's message to its log record: ${result.timerRoundTripMedianMs} ms (median of 20)`);
    console.log(`  one call while stocktake computes: ${result.callBesideComputationMedianMs} ms (median of 20)`);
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
