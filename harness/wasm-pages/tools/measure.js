// Drive one of the two pages in a headless browser, as a user would, and measure it.
//   node --experimental-websocket measure.js APP SITE_DIR OUT_DIR [--url BASE] [--browser EXE]
// APP is repl or todo. Without --url it serves SITE_DIR itself (serve.js) and runs
//   cold     first load, nothing cached (runtime, world and page from the server)
//   use      the page is used: forms typed (repl), items added and ticked (todo)
//   warm     reload, everything from the service worker's cache
//   offline  the server is stopped and the page is loaded again
// With --url (a published copy, BASE ends in /) there is no server to stop: cold,
// use and warm only, and no transfer sizes.
// Writes OUT_DIR/measurements-APP.json, a transcript on stdout, and PNG frames in
// OUT_DIR/frames-APP for the video. Exits 1 when the page does not answer.
const { spawn, execFileSync } = require('child_process');
const fs = require('fs');
const os = require('os');
const path = require('path');
const { start } = require('./serve.js');

const [app, siteArg, outArg, ...rest] = process.argv.slice(2);
const option = (name) => (rest.includes(name) ? rest[rest.indexOf(name) + 1] : null);
const site = path.resolve(siteArg);
const out = path.resolve(outArg);
const remote = option('--url');
const browser = option('--browser') || process.env.BROWSER_EXE || 'C:\\Program Files (x86)\\Microsoft\\Edge\\Application\\msedge.exe';
const frames = path.join(out, 'frames-' + app);
const sleep = (ms) => new Promise((resolve) => setTimeout(resolve, ms));
const median = (list) => [...list].sort((a, b) => a - b)[Math.floor(list.length / 2)];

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
        setTimeout(() => reject(new Error(method + ': no answer in 60 s')), 60000).unref();
        socket.send(JSON.stringify({ id, method, params }));
      }),
      close: () => socket.close(),
    });
  });
}

(async () => {
  fs.mkdirSync(frames, { recursive: true });
  for (const f of fs.readdirSync(frames)) fs.unlinkSync(path.join(frames, f));
  const local = remote ? null : await start(site, 0);
  const log = local ? local.log : [];
  const url = remote ? remote + app + '/' : `http://127.0.0.1:${local.port}/${app}/`;
  const profile = fs.mkdtempSync(path.join(os.tmpdir(), 'wasm-pages-8f3d-'));
  const debugPort = 9300 + Math.floor(Math.random() * 500);
  const child = spawn(browser, [
    '--headless=new', `--remote-debugging-port=${debugPort}`, `--user-data-dir=${profile}`,
    '--no-first-run', '--no-default-browser-check', '--window-size=900,900', 'about:blank',
  ], { stdio: 'ignore' });
  const result = { app, browser: path.basename(browser), url: remote ? url : `http://127.0.0.1:<port>/${app}/` };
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
      for (let i = 0; i < count; i++) fs.writeFileSync(path.join(frames, `f${String(frame++).padStart(4, '0')}.png`), Buffer.from(data, 'base64'));
    };
    const until = async (expression, what, seconds = 60) => {
      for (let i = 0; i < seconds * 40; i++) {
        if (await evaluate(expression).catch(() => false)) return;
        await sleep(25);
      }
      const problem = await evaluate('window.results && window.results.problem').catch(() => null);
      throw new Error(`${what}: not within ${seconds} s` + (problem ? '; the page says: ' + problem : ''));
    };
    // The page has answered: the repl its first form, the to-do its first tree, and nothing is on its way.
    const ready = app === 'repl'
      ? 'window.results && window.results.calls.length >= 1'
      : 'window.results && window.results.commit !== null && !busy && outgoing.length === 0';
    const idle = app === 'repl' ? 'pending.size === 0' : '!busy && outgoing.length === 0';

    const load = async (label) => {
      const before = log.length;
      await cdp.send('Page.navigate', { url });
      await until(ready, label + ' load');
      const page = await evaluate('window.results');
      const requests = log.slice(before);
      result[label] = {
        firstAnswerMs: Math.round(app === 'repl' ? page.firstAnswerMs : page.firstTreeMs),
        runtimeReadyMs: Math.round(page.boot.runtimeMs),
        worldFetchedMs: Math.round(page.boot.fetchMs),
        worldBootedMs: Math.round(page.boot.bootMs),
        firstCallLispMs: +page.calls[0].lispMs.toFixed(1),
        worldBytes: page.boot.worldBytes,
        wasmMemoryMiB: page.memoryMiB,
        controlledByServiceWorker: page.serviceWorker,
      };
      if (local) {
        result[label].requestsToServer = requests.length;
        result[label].bytesFromServer = requests.reduce((sum, r) => sum + r.bytes, 0);
      }
      const shown = app === 'repl' ? `${page.calls[0].form} => ${page.calls[0].value}`
        : await evaluate(`'tree at commit ' + view.commit + ': ' + [...document.querySelectorAll('#app .ui-checkbox')].map((e) => (e.querySelector('input').checked ? '[x] ' : '[ ] ') + e.querySelector('.ui-label').textContent).join(' | ') + ' | ' + document.querySelector('#app [data-handle]').ownerDocument.querySelectorAll('#app .ui-text')[0].textContent`);
      console.log(`${label}: first ${app === 'repl' ? 'answer' : 'tree'} ${result[label].firstAnswerMs} ms after page start` +
        (local ? `; ${requests.length} requests, ${result[label].bytesFromServer} bytes from the server` : '') +
        `; service worker in control: ${page.serviceWorker}; WebAssembly memory ${page.memoryMiB.toFixed(1)} MiB`);
      console.log(`  ${shown}`);
      result[label].shown = shown;
      return requests;
    };

    await shot(4);
    const coldRequests = await load('cold');
    if (local) {
      // One entry per file: the service worker fetches each a second time to fill its cache.
      result.transfer = [...new Map(coldRequests.filter((r) => r.status === 200).map((r) => [r.name, { name: r.name, raw: r.raw, sent: r.bytes }])).values()];
      result.transferTotal = result.transfer.reduce((sum, r) => sum + r.sent, 0);
      console.log(`  files: ${result.transfer.length}, ${result.transferTotal} bytes sent once`);
    }
    await shot(12);
    await evaluate('navigator.serviceWorker.ready.then(() => true)');
    await sleep(remote ? 4000 : 800); // let the service worker finish filling its cache

    result.calls = [];
    if (app === 'repl') {
      const forms = ['(expt 2 200)', '(defun fact (n) (if (< n 2) 1 (* n (fact (1- n)))))', '(fact 30)',
        '(format t "~r~%" 1234567)', '(reduce #\'+ (loop for i below 100000 collect i))', '(car 1)', '(hello "the same image")'];
      let n = 1;
      for (const form of forms) {
        for (let i = 0; i < form.length; i += 6) {
          await evaluate(`document.getElementById('form').value = ${JSON.stringify(form.slice(0, i + 6))}`);
          await shot();
        }
        await evaluate(`document.getElementById('call').requestSubmit()`);
        n += 1;
        await until(`window.results.calls.length >= ${n}`, form);
        const call = await evaluate(`window.results.calls[${n - 1}]`);
        result.calls.push({ form, value: call.value, lispMs: +call.lispMs.toFixed(2), roundTripMs: +call.roundTripMs.toFixed(2) });
        console.log(`call: ${form}\n  => ${String(call.value).replace(/\n/g, '\n     ')}  (${call.lispMs.toFixed(2)} ms in Lisp, ${call.roundTripMs.toFixed(2)} ms round trip)`);
        await shot(8);
      }
      const many = await evaluate(`(async () => { const t = []; for (let i = 0; i < 50; i++) { const a = await call('(+ 1 2)'); t.push(a.roundTripMs); } t.sort((x, y) => x - y); return { median: t[25], max: t[49] }; })()`);
      result.roundTrip50 = { request: '(+ 1 2)', medianMs: +many.median.toFixed(3), maxMs: +many.max.toFixed(3) };
      console.log(`50 calls of (+ 1 2): median ${many.median.toFixed(3)} ms, max ${many.max.toFixed(3)} ms round trip`);
    } else {
      // What a user does, through the DOM that dom-view.js drew: no call into the view end from here.
      const step = async (label, script, hold = 6) => {
        const before = await evaluate('window.results.calls.length');
        await evaluate(script);
        await until(`window.results.calls.length > ${before} && ${idle}`, label);
        const calls = (await evaluate('window.results.calls')).slice(before);
        const state = await evaluate(`({ commit: view.commit, items: [...document.querySelectorAll('#app .ui-checkbox')].map((e) => (e.querySelector('input').checked ? '[x] ' : '[ ] ') + e.querySelector('.ui-label').textContent), summary: [...document.querySelectorAll('#app .ui-text')][0].textContent, problem: window.results.problem })`);
        if (state.problem) throw new Error('the page reports: ' + state.problem);
        const lispMs = calls.reduce((sum, c) => sum + c.lispMs, 0);
        const roundTripMs = calls.reduce((sum, c) => sum + c.roundTripMs, 0);
        result.calls.push({ label, commit: state.commit, lispMs: +lispMs.toFixed(2), roundTripMs: +roundTripMs.toFixed(2), items: state.items, summary: state.summary });
        await shot(hold);
        return state;
      };
      const type = async (text) => {
        for (let i = 1; i <= text.length; i += 3) {
          await step(`type "${text.slice(0, i + 2)}"`,
            `(() => { const input = document.querySelector('#app .ui-text-input input'); input.value = ${JSON.stringify(text.slice(0, i + 2))}; input.dispatchEvent(new Event('input', { bubbles: true })); })()`, 1);
        }
      };
      const click = (label, selector, index = 0) => step(label, `document.querySelectorAll(${JSON.stringify(selector)})[${index}].click()`, 8);
      const say = (label, state) => console.log(`${label}\n  commit ${state.commit}: ${state.items.join(' | ')} | ${state.summary}`);

      await type('Publish the post');
      say('typed "Publish the post" (one event for each three characters), then clicked Add:', await click('click Add', '#app .ui-button', 0));
      say('ticked the second item:', await click('tick item 2', '#app .ui-checkbox input', 1));
      await type('Read it offline');
      say('typed "Read it offline" and pressed Enter:', await step('press Enter',
        `document.querySelector('#app .ui-text-input input').dispatchEvent(new KeyboardEvent('keydown', { key: 'Enter', bubbles: true, cancelable: true }))`, 8));
      const removed = await click('remove item 1', '#app .ui-stack .ui-stack .ui-button', 0);
      say('clicked Remove on the first item:', removed);
      const cleared = await click('click Clear done', '#app .ui-button:not(:disabled)', -1 + (await evaluate(`document.querySelectorAll('#app .ui-button:not(:disabled)').length`)));
      say('clicked Clear done:', cleared);
      if (cleared.items.length !== 2 || cleared.summary !== '0 of 2 done') throw new Error('the list is not what the steps make: ' + JSON.stringify(cleared));
      const lisp = result.calls.map((c) => c.lispMs);
      const trips = result.calls.map((c) => c.roundTripMs);
      result.events = { count: result.calls.length, medianLispMs: median(lisp), maxLispMs: Math.max(...lisp), medianRoundTripMs: median(trips), maxRoundTripMs: Math.max(...trips) };
      console.log(`${result.events.count} events: median ${result.events.medianLispMs} ms in Lisp (max ${result.events.maxLispMs}), median ${result.events.medianRoundTripMs} ms from the event to the redrawn tree (max ${result.events.maxRoundTripMs})`);
      const wire = await evaluate(`document.getElementById('wire').children.length`);
      console.log(`${wire} messages on the wire`);
    }
    result.wasmMemoryAfterUseMiB = await evaluate('window.results.memoryMiB');
    console.log(`WebAssembly memory after use ${result.wasmMemoryAfterUseMiB.toFixed(1)} MiB`);

    await load('warm');
    if (!result.warm.controlledByServiceWorker) throw new Error('the reload was not served by the service worker');
    await shot(12);

    if (local) {
      await new Promise((resolve) => { local.server.closeAllConnections(); local.server.close(resolve); });
      await load('offline');
      await shot(16);
    }
    cdp.close();
  } finally {
    // The launcher's children outlive it: stop the whole tree it started.
    try { execFileSync('taskkill', ['/pid', String(child.pid), '/T', '/F'], { stdio: 'ignore' }); } catch (error) { child.kill(); }
    if (local) local.server.close();
    await sleep(500);
    try { fs.rmSync(profile, { recursive: true, force: true }); } catch (error) { /* browser still exiting */ }
  }
  result.frames = frame;
  fs.writeFileSync(path.join(out, `measurements-${app}${remote ? '-published' : ''}.json`), JSON.stringify(result, null, 2));
  console.log(`measurements: ${frame} frames`);
  process.exit(0);
})().catch((error) => { console.error('FAILED', error); process.exit(1); });
