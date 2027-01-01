// Use the notes page in a headless browser as a person would, reloads included: check what
// it shows, measure it, take the frames of the video.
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
const browser = process.argv[4] || 'C:\\Program Files (x86)\\Microsoft\\Edge\\Application\\msedge.exe';
const frames = path.join(out, 'frames');
const sleep = (ms) => new Promise((resolve) => setTimeout(resolve, ms));
const median = (all) => [...all].sort((a, b) => a - b)[all.length >> 1];
const round = (value, digits = 1) => Number(value.toFixed(digits));
let failed = 0;

function check(name, got, want) {
  const ok = JSON.stringify(got) === JSON.stringify(want);
  if (!ok) failed++;
  console.log(`  ${ok ? 'ok  ' : 'FAIL'} ${name}: ${JSON.stringify(got)}${ok ? '' : ' wanted ' + JSON.stringify(want)}`);
}

async function until(what, test, ms = 15000) {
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

let frame = 0;

// A tab with the page at URL.
async function openTab(cdp, url) {
  const { targetId } = await cdp.send('Target.createTarget', { url: 'about:blank' });
  const { sessionId } = await cdp.send('Target.attachToTarget', { targetId, flatten: true });
  const send = (method, params) => cdp.send(method, params, sessionId);
  await send('Page.enable');
  const evaluate = async (expression) => {
    const { result, exceptionDetails } = await send('Runtime.evaluate', { expression, awaitPromise: true, returnByValue: true });
    if (exceptionDetails) throw new Error(exceptionDetails.exception?.description ?? exceptionDetails.text);
    return result.value;
  };
  const settled = (what, expression) => until(what, async () => { try { return await evaluate(expression); } catch { return false; } });
  const tab = {
    evaluate, send,
    go: async (to) => { await evaluate('window.leaving = true'); await send('Page.navigate', { url: to }); await settled('the page', "!window.leaving && document.readyState === 'complete'"); },
    // The page has its notes: what the first answer brought.
    ready: () => settled('the notes', '!window.leaving && window.results && window.results.answers > 0 && window.results.ready !== null'),
    reload: async () => { await evaluate('window.leaving = true'); await send('Page.reload'); await tab.ready(); },
    close: () => cdp.send('Target.closeTarget', { targetId }),
    notes: () => evaluate("[...document.querySelectorAll('#notes li:not(.none)')].map((li) => li.textContent)"),
    text: (id) => evaluate(`document.getElementById('${id}').hidden ? null : document.getElementById('${id}').textContent`),
    shoot: async (count = 1) => {
      const { data } = await send('Page.captureScreenshot', { format: 'png' });
      for (let i = 0; i < count; i++) fs.writeFileSync(path.join(frames, `f${String(frame++).padStart(4, '0')}.png`), Buffer.from(data, 'base64'));
    },
    press: async (button) => {
      const before = await evaluate('window.results.answers');
      await evaluate(`document.querySelector('${button}').click()`);
      await until('the answer', () => evaluate(`window.results.answers > ${before}`));
    },
    // Type a note and press Add; with FILM, take frames.
    add: async (text, film) => {
      for (let i = 1; i <= text.length; i += film ? 2 : text.length) {
        await evaluate(`document.getElementById('text').value = ${JSON.stringify(text.slice(0, film ? i + 1 : undefined))}`);
        if (film) await tab.shoot();
      }
      await tab.press('#add button');
      if (film) await tab.shoot(8);
    },
  };
  await tab.go(url);
  return tab;
}

// Flush and start times of a store of KIND, in tab of its own.
async function measure(cdp, url) {
  const tab = await openTab(cdp, url);
  await tab.ready();
  const kind = await tab.evaluate('window.results.state.kind');
  const starts = async () => {
    const all = [];
    for (let i = 0; i < 9; i++) {
      await tab.reload();
      all.push(await tab.evaluate('({ ...window.results.ready, firstAnswerMs: window.results.firstAnswerMs })'));
    }
    return Object.fromEntries(['prepareMs', 'startMs', 'firstAnswerMs'].map((key) => [key, round(median(all.map((one) => one[key])))]));
  };
  // The time of (flush) in Lisp, after a file of that size was written. On IndexedDB this
  // is only the start of it.
  const flush = async (bytes) => {
    const all = [];
    for (let i = 0; i < 15; i++) {
      const answer = await tab.evaluate(`call('save-file', { name: 'file', bytes: ${bytes} })`);
      if (!answer.ok) throw new Error(JSON.stringify(answer.error));
      all.push(answer.value);
    }
    return round(median(all));
  };
  const result = { kind, startEmpty: await starts(), flushMs: { '100 bytes': await flush(100), '1 MB': await flush(1_000_000) } };
  result.startWith1MB = await starts();
  for (let i = 0; i < 10; i++) await tab.evaluate(`call('save-file', { name: 'more-${i}', bytes: 1000000 })`);
  await sleep(300);
  result.startWith11MB = await starts();
  await tab.press('#forget');
  await tab.close();
  return result;
}

(async () => {
  fs.rmSync(frames, { recursive: true, force: true });
  fs.mkdirSync(frames, { recursive: true });
  const { server, log, port } = await start(site, 0);
  const origin = `http://127.0.0.1:${port}`;
  const profile = fs.mkdtempSync(path.join(os.tmpdir(), 'web-worker-storage-'));
  const debugPort = 9300 + Math.floor(Math.random() * 500);
  const child = spawn(browser, ['--headless=new', `--remote-debugging-port=${debugPort}`, `--user-data-dir=${profile}`,
    '--no-first-run', '--no-default-browser-check', '--window-size=760,520', 'about:blank'], { stdio: 'ignore' });
  const result = {};
  try {
    const cdp = await connect(debugPort);
    result.browser = cdp.version;
    console.log(`  ${result.browser}`);

    console.log('opened as a file');
    const tab = await openTab(cdp, pathToFileURL(path.join(site, 'index.html')).href);
    const shown = await tab.text('notice');
    check('the page says what to do', [shown.includes('opened as a file'), shown.includes('serve.js work/out/site 8481')], [true, true]);

    console.log('the first visit');
    await tab.go(`${origin}/`);
    await tab.ready();
    check('no notes, and where they will be', [await tab.notes(), (await tab.text('stats')).split(' · ')[0]],
          [[], "0 notes in /notes/notes.txt, in the browser's origin private file system"]);
    check('octets cross the bridge, says Lisp', await tab.evaluate('window.results.ready.octets'), 'native');
    check('requests that failed', log.filter((r) => r.status !== 200).map((r) => r.name), []);
    result.downloadBytes = [...new Map(log.map((r) => [r.name, r.bytes])).values()].reduce((sum, bytes) => sum + bytes, 0);
    await tab.shoot(10);
    await tab.add('buy tea', true);
    await tab.add('call Ada about the π bug', true);
    check('two notes, saved', [await tab.notes(), (await tab.text('stats')).includes('saved')], [['buy tea', 'call Ada about the π bug'], true]);

    console.log('the page is reloaded');
    await sleep(1100); // so that the page shows another start time
    await tab.reload();
    check('the notes are still there', await tab.notes(), ['buy tea', 'call Ada about the π bug']);
    await tab.shoot(20);
    await tab.add('water the plants', true);

    console.log('a second tab');
    const second = await openTab(cdp, `${origin}/`);
    await second.ready();
    check('is told so, and works in memory', [await second.notes(), await second.text('notice')],
          [[], 'Notes written here are not kept. There is no persistent storage: another tab or worker has the storage open']);
    await second.add('not kept');
    check('its note is not in the first tab after a reload', [await second.notes(), (await tab.reload(), await tab.notes())],
          [['not kept'], ['buy tea', 'call Ada about the π bug', 'water the plants']]);
    await tab.close();
    await second.reload();
    check('the first tab is closed, the second reloaded: it has the notes', [await second.notes(), await second.text('notice')],
          [['buy tea', 'call Ada about the π bug', 'water the plants'], null]);
    await second.shoot(12);

    console.log('forget everything');
    await second.press('#forget');
    check('no notes', await second.notes(), []);
    await second.shoot(10);
    await second.reload();
    check('none after a reload either', await second.notes(), []);
    await second.shoot(14);

    console.log('the browser gives no more room (a quota of 1 MB)');
    await second.add('kept');
    await second.send('Storage.overrideQuotaForOrigin', { origin, quotaSize: 1_000_000 });
    const full = await second.evaluate("call('save-file', { name: 'big', bytes: 6000000 }).then(() => call('notes')).then((a) => a.value.problem)");
    check('storage-full, with the restart continue', full.startsWith('The browser gives the storage no more room'), true);
    await second.reload();
    check('what was saved before is there', await second.notes(), ['kept']);
    await second.press('#forget');
    await second.close();

    console.log('measured (medians)');
    const fresh = `http://localhost:${port}/`; // another origin: the quota above is not its
    result.stores = [await measure(cdp, fresh), await measure(cdp, `${fresh}?kind=idbfs`)];
    for (const { kind, startEmpty, flushMs, startWith1MB, startWith11MB } of result.stores) {
      console.log(`  ${kind}: (flush) ${flushMs['100 bytes']} ms for a file of 100 bytes, ${flushMs['1 MB']} ms for 1 MB` +
        (kind === 'idbfs' ? ' (it only starts the work)' : ''));
      for (const [name, times] of [['an empty store', startEmpty], ['1 MB', startWith1MB], ['11 MB', startWith11MB]]) {
        console.log(`  ${kind}, ${name}: open and read ${times.prepareMs} ms, start-app with the mount ${times.startMs} ms, ` +
          `first answer ${times.firstAnswerMs} ms after the page started`);
      }
    }
    console.log(`  download ${result.downloadBytes} bytes`);
    result.frames = frame;
    cdp.close();
  } finally {
    // The launcher's children outlive it: stop the tree this script started.
    try { execFileSync('taskkill', ['/pid', String(child.pid), '/T', '/F'], { stdio: 'ignore' }); } catch { child.kill(); }
    server.close();
    await until('the browser to leave its profile', () => {
      try { fs.rmSync(profile, { recursive: true, force: true }); return true; } catch { return false; }
    });
  }
  fs.writeFileSync(path.join(out, 'measurements.json'), JSON.stringify(result, null, 2) + '\n');
  console.log(failed ? `${failed} FAILED` : 'all passed');
  process.exit(failed ? 1 : 0);
})().catch((error) => { console.error('FAILED', error); process.exit(1); });