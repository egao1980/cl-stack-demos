// A headless Chromium with a fresh profile, driven over its DevTools port.
//   withBrowser(EXE, async ({ version, open, evaluate }) => ...)
const { spawn, execFileSync } = require('child_process');
const fs = require('fs');
const os = require('os');
const path = require('path');

const DEFAULT = process.env.BROWSER_EXE || 'C:\\Program Files (x86)\\Microsoft\\Edge\\Application\\msedge.exe';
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

async function withBrowser(exe, use) {
  const profile = fs.mkdtempSync(path.join(os.tmpdir(), 'wasm-threads-'));
  const port = 9800 + Math.floor(Math.random() * 150);
  const child = spawn(exe || DEFAULT, ['--headless=new', `--remote-debugging-port=${port}`, `--user-data-dir=${profile}`,
    '--no-first-run', '--no-default-browser-check', '--use-mock-keychain', 'about:blank'], { stdio: 'ignore' });
  try {
    const cdp = await session(await devtools(port));
    await cdp.send('Page.enable');
    await cdp.send('Runtime.enable');
    const evaluate = async (expression) => {
      const r = await cdp.send('Runtime.evaluate', { expression, awaitPromise: true, returnByValue: true });
      if (r.exceptionDetails) throw new Error(r.exceptionDetails.text + ' ' + JSON.stringify(r.exceptionDetails.exception));
      return r.result.value;
    };
    // Open URL and wait until its title is done, or only until it has loaded.
    const open = async (url, untilDone = true) => {
      await cdp.send('Page.navigate', { url });
      for (let i = 0; i < 960; i++) {
        await sleep(250);
        if (await evaluate(untilDone ? 'document.title === "done"' : `document.readyState === "complete" && location.href === ${JSON.stringify(url)}`).catch(() => false)) return;
      }
      throw new Error(`${url} was not done within 240 s`);
    };
    const result = await use({ version: (await cdp.send('Browser.getVersion')).product, open, evaluate });
    cdp.close();
    return result;
  } finally {
    // The launcher's children outlive it: stop the tree this script started, by its process id.
    try { execFileSync('taskkill', ['/pid', String(child.pid), '/T', '/F'], { stdio: 'ignore' }); } catch (error) { child.kill(); }
    await sleep(500);
    try { fs.rmSync(profile, { recursive: true, force: true }); } catch (error) { /* browser still exiting */ }
  }
}

module.exports = { withBrowser, sleep };
