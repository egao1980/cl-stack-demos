// Drive the application in a headless Chromium browser over its debugging protocol. Used by
// measure.js and check-static.js.
'use strict';
const { spawn, execFileSync } = require('node:child_process');

const EDGE = process.env.BROWSER || 'C:\\Program Files (x86)\\Microsoft\\Edge\\Application\\msedge.exe';
const sleep = (ms) => new Promise((resolve) => setTimeout(resolve, ms));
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
  const listeners = [];
  let next = 0;
  socket.onmessage = ({ data }) => {
    const message = JSON.parse(data);
    const { id, result, error } = message;
    if (!id) listeners.forEach((listener) => listener(message));
    if (!waiting.has(id)) return;
    const { resolve, reject } = waiting.get(id);
    waiting.delete(id);
    if (error) reject(new Error(error.message)); else resolve(result);
  };
  return {
    version: Browser,
    on: (listener) => listeners.push(listener),
    close: () => socket.close(),
    send: (method, params = {}, sessionId = undefined) => new Promise((resolve, reject) => {
      waiting.set(++next, { resolve, reject });
      socket.send(JSON.stringify({ id: next, method, params, sessionId }));
    }),
  };
}

// Start BROWSER on PROFILE.
async function launch(browser, profile, options = []) {
  const debugPort = 9300 + Math.floor(Math.random() * 500);
  const child = spawn(browser, ['--headless=new', `--remote-debugging-port=${debugPort}`, `--user-data-dir=${profile}`,
    '--no-first-run', '--no-default-browser-check', '--use-mock-keychain', '--window-size=760,700', ...options, 'about:blank'], { stdio: 'ignore' });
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
    // Evaluate EXPRESSION in the web worker of the page.
    inWorker: async (expression) => {
      let worker = null;
      cdp.on(({ method, params, sessionId: from }) => {
        if (method === 'Target.attachedToTarget' && from === sessionId && params.targetInfo.type === 'worker') worker = params.sessionId;
      });
      const attach = (autoAttach) => send('Target.setAutoAttach', { autoAttach, waitForDebuggerOnStart: false, flatten: true });
      await attach(true);
      await until('the worker', () => worker);
      const { result, exceptionDetails } = await cdp.send('Runtime.evaluate', { expression, returnByValue: true, awaitPromise: true }, worker);
      await attach(false);
      if (exceptionDetails) throw new Error(exceptionDetails.exception?.description ?? exceptionDetails.text);
      return result.value;
    },
    // Refresh, and count the octets that Lisp takes from the bridge into its vectors. What
    // crosses as base64 is not counted.
    countedRefresh: async () => {
      await tab.inWorker(`(async () => {
        const functions = (await lisp).hostFunctions; // the VM's own: vmOptions makes a table
        const take = functions['js-bridge-take'];
        let taken = 0;
        functions['js-bridge-take'] = (text) => { // "PARCEL ADDRESS LENGTH ..."
          text.split(' ').forEach((number, i) => { if (i > 0 && i % 2 === 0) taken += Number(number); });
          return take(text);
        };
        self.uncount = () => { functions['js-bridge-take'] = take; return taken; };
      })()`);
      await tab.refresh();
      return tab.inWorker('uncount()');
    },
    close: () => cdp.send('Target.closeTarget', { targetId }),
    edition: async () => (await text("document.querySelector('#app .ui-text')")).replace(/,.*/, ''),
    origin: () => text("document.querySelectorAll('#app .ui-body > .ui-text')[1]"),
    failure: () => text("document.querySelector('#app .ui-code-block')"),
    unsaved: () => text("document.querySelectorAll('#app .ui-code-block')[1]"),
    id: (id) => text(`document.getElementById('${id}')`),
    rows: () => evaluate("document.querySelectorAll('#app .ui-item-list > .ui-stack').length"),
    results: () => evaluate('window.results'),
  };
  if (url) await tab.go(url);
  return tab;
}

module.exports = { EDGE, sleep, check, until, launch, openTab, failures: () => failed };
