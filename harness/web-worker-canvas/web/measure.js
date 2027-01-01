// The site in a headless browser with a new profile: tests.html (pixels read back, text
// widths, where to draw, frames), then index.html as a person uses it, with the frames of
// the video.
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
const RUNS = 7;
const sleep = (ms) => new Promise((resolve) => setTimeout(resolve, ms));
const median = (all) => [...all].sort((a, b) => a - b)[all.length >> 1];
let failed = 0;
let passed = 0;

function check(name, ok, detail = '') {
  if (ok) passed++; else failed++;
  console.log(`  ${ok ? 'ok  ' : 'FAIL'} ${name}${detail ? ': ' + detail : ''}`);
}

async function until(what, test, ms = 120000) {
  for (const end = Date.now() + ms; Date.now() < end; await sleep(20)) {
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

async function launch(profile) {
  const debugPort = 9300 + Math.floor(Math.random() * 500);
  const child = spawn(browser, ['--headless=new', '--use-mock-keychain', `--remote-debugging-port=${debugPort}`, `--user-data-dir=${profile}`,
    '--no-first-run', '--no-default-browser-check', '--window-size=900,720', 'about:blank'], { stdio: 'ignore' });
  const cdp = await connect(debugPort);
  // The launcher's children outlive it: stop the tree this script started.
  const kill = () => { if (process.platform !== 'win32') return child.kill(); try { execFileSync('taskkill', ['/pid', String(child.pid), '/T', '/F'], { stdio: 'ignore' }); } catch { child.kill(); } };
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

async function openTab(cdp, context) {
  const { targetId } = await cdp.send('Target.createTarget', { url: 'about:blank', browserContextId: context });
  const { sessionId } = await cdp.send('Target.attachToTarget', { targetId, flatten: true });
  const send = (method, params) => cdp.send(method, params, sessionId);
  await send('Page.enable');
  const evaluate = async (expression) => {
    const { result, exceptionDetails } = await send('Runtime.evaluate', { expression, awaitPromise: true, returnByValue: true });
    if (exceptionDetails) throw new Error(exceptionDetails.exception?.description ?? exceptionDetails.text);
    return result.value;
  };
  const settled = (what, expression, ms) => until(what, async () => { try { return await evaluate(expression); } catch { return false; } }, ms);
  const tab = {
    evaluate, send, settled,
    go: async (url, what, expression) => {
      await evaluate('window.leaving = true');
      await send('Page.navigate', { url });
      return settled(what, `!window.leaving && (${expression})`);
    },
    picture: () => settled('a picture', '!window.leaving && window.results && window.results.firstPictureMs !== null'),
    results: () => evaluate('window.results'),
    close: () => cdp.send('Target.closeTarget', { targetId }),
    // The middle of the canvas as the screen has it: [r, g, b] of some pixels.
    screenshot: async () => Buffer.from((await send('Page.captureScreenshot', { format: 'png' })).data, 'base64'),
    // COUNT frames for the video, with a caption that is not part of the page.
    shoot: async (count, caption) => {
      await evaluate(`(() => {
        let bar = document.getElementById('caption');
        if (!bar) {
          bar = document.createElement('div');
          bar.id = 'caption';
          bar.style = 'position:fixed;left:0;right:0;bottom:0;padding:.6rem 1rem;background:#1b1f24;color:#fff;text-align:center;font:16px system-ui';
          document.body.append(bar);
        }
        bar.textContent = ${JSON.stringify(caption)};
      })()`);
      for (let i = 0; i < count; i++) {
        fs.writeFileSync(path.join(frames, `f${String(frame++).padStart(4, '0')}.png`), await tab.screenshot());
        if (count > 1) await sleep(60);
      }
    },
  };
  return tab;
}

(async () => {
  fs.rmSync(frames, { recursive: true, force: true });
  fs.mkdirSync(frames, { recursive: true });
  const profile = fs.mkdtempSync(path.join(os.tmpdir(), 'web-worker-canvas-'));
  const result = {};
  const server = await start(site, 0);
  const url = `http://127.0.0.1:${server.port}/`;
  const { cdp, quit } = await launch(profile);
  try {
    result.browser = cdp.version;
    console.log(`  ${result.browser}, a new profile`);

    console.log('opened as a file');
    let tab = await openTab(cdp);
    await tab.send('Page.navigate', { url: pathToFileURL(path.join(site, 'index.html')).href });
    const shown = await tab.settled('the notice', "!document.getElementById('notice').hidden && document.getElementById('notice').textContent");
    check('the page says what to do', shown.includes('opened as a file') && shown.includes('node web/serve.js work/out/site 8496'));

    console.log('tests.html: what Lisp draws, read back');
    await tab.go(`${url}tests.html`, 'the tests', 'window.results && window.results.done');
    const tests = await tab.results();
    for (const { name, ok, detail } of tests.checks) check(name, ok, detail);
    Object.assign(result, tests.measured);
    result.conformanceFailures = tests.conformanceFailures;

    console.log('index.html: the chart');
    const before = server.log.length;
    await tab.go(url, 'a picture', 'window.results && window.results.firstPictureMs !== null');
    let page = await tab.results();
    check('the chart is drawn', page.operations > 30 && page.pictures >= 1, `${page.operations} operations, ${page.lastMs.toFixed(1)} ms in Lisp`);
    check('requests that failed', server.log.slice(before).filter((r) => r.status >= 400).length === 0);
    // The canvas on the screen: not blank, and as many pixels as the device has. The element
    // has its new size once the worker's picture is on the page.
    await tab.settled('the picture on the page', "document.getElementById('main').width === Math.round(document.getElementById('main').getBoundingClientRect().width * devicePixelRatio)", 5000).catch(() => {});
    const look = await tab.evaluate(`(async () => {
      const canvas = document.getElementById('main');
      const box = canvas.getBoundingClientRect();
      return { width: canvas.width, height: canvas.height, cssWidth: Math.round(box.width), cssHeight: Math.round(box.height), ratio: devicePixelRatio };
    })()`);
    check('the canvas has the pixels of its box', look.width === Math.round(look.cssWidth * look.ratio) && look.height === Math.round(look.cssHeight * look.ratio), JSON.stringify(look));
    const first = await tab.screenshot();
    await tab.shoot(14, 'A chart built by canvas-protocol and drawn by Lisp in a web worker');

    await tab.evaluate(`(() => { const p = document.getElementById('points'); p.value = 72; p.dispatchEvent(new Event('input')); })()`);
    await tab.settled('more points', 'window.results.pictures >= 2');
    await sleep(200);
    const more = await tab.screenshot();
    check('more points: another picture', !more.equals(first));
    await tab.shoot(12, 'More points: the page sends a number, Lisp draws again');

    await tab.evaluate(`document.getElementById('frame').style.width = '30rem'; document.getElementById('frame').style.height = '18rem'`);
    await tab.settled('the smaller picture', `document.getElementById('main').width === Math.round(document.getElementById('main').getBoundingClientRect().width * devicePixelRatio) && window.results.pictures >= 3`);
    await sleep(200);
    page = await tab.results();
    check('a smaller box: Lisp lays the chart out again', page.pictures >= 3, `${page.pictures} pictures`);
    await tab.shoot(12, 'The canvas is resized: laid out again, not stretched');

    await tab.send('Emulation.setDeviceMetricsOverride', { width: 900, height: 720, deviceScaleFactor: 2, mobile: false });
    await tab.settled('two pixels a unit', `devicePixelRatio === 2 && document.getElementById('main').width === Math.round(document.getElementById('main').getBoundingClientRect().width * 2)`);
    check('a device pixel ratio of 2: twice the pixels each way', true, await tab.evaluate(`document.getElementById('main').width + ' x ' + document.getElementById('main').height`));
    await sleep(200);
    await tab.shoot(10, 'Device pixel ratio 2: drawn on four times the pixels');
    await tab.send('Emulation.clearDeviceMetricsOverride');
    await tab.settled('one pixel a unit', `devicePixelRatio === 1 && document.getElementById('main').width === Math.round(document.getElementById('main').getBoundingClientRect().width)`);

    await tab.send('Emulation.setEmulatedMedia', { features: [{ name: 'prefers-color-scheme', value: 'dark' }] });
    const pictures = (await tab.results()).pictures;
    await tab.settled('the dark picture', `window.results.pictures > ${pictures}`);
    await sleep(200);
    check('a dark scheme: another picture', !(await tab.screenshot()).equals(more));
    await tab.shoot(12, 'The dark scheme of the system');

    await tab.evaluate(`(() => { const a = document.getElementById('animate'); a.checked = true; a.dispatchEvent(new Event('change')); })()`);
    await tab.settled('frames', 'window.results.fps !== null');
    await tab.shoot(40, 'Animated: Lisp asks the browser for each frame');
    page = await tab.results();
    result.pageAnimation = { framesPerSecond: Math.round(page.fps) };
    check('animated', page.frames > 10 && page.fps > 2, `${page.fps.toFixed(0)} frames a second while the frames of the video are taken`);
    await tab.evaluate(`(() => { const a = document.getElementById('animate'); a.checked = false; a.dispatchEvent(new Event('change')); })()`);
    await sleep(300);
    const stopped = (await tab.results()).frames;
    await sleep(300);
    check('and stopped', (await tab.results()).frames === stopped);
    await tab.shoot(8, 'Stopped');
    await tab.close();

    // First visits, each in a context of its own: no cache.
    const visits = [];
    let download = null;
    for (let i = 0; i < RUNS; i++) {
      const { browserContextId } = await cdp.send('Target.createBrowserContext');
      const visit = await openTab(cdp, browserContextId);
      const from = server.log.length;
      await visit.go(url, 'a picture', 'window.results && window.results.firstPictureMs !== null');
      visits.push(await visit.results());
      const sent = server.log.slice(from).filter((r) => r.status === 200);
      download ??= { files: sent.length, bytes: sent.reduce((sum, r) => sum + r.bytes, 0), names: sent.map((r) => r.name) };
      await cdp.send('Target.disposeBrowserContext', { browserContextId });
    }
    result.firstVisit = {
      firstPictureMs: Math.round(median(visits.map((r) => r.firstPictureMs))),
      bootMs: Math.round(median(visits.map((r) => r.bootMs))),
      pictureMs: Number(median(visits.map((r) => r.lastMs)).toFixed(1)),
    };
    result.download = download;
    result.frames = frame;
    console.log(`measured (medians of ${RUNS} first visits)`);
    console.log(`  first picture ${result.firstVisit.firstPictureMs} ms after the page started; the world boots in ${result.firstVisit.bootMs} ms; the first picture takes Lisp ${result.firstVisit.pictureMs} ms`);
    console.log(`  download ${download.bytes} bytes in ${download.files} files (brotli): ${download.names.join(' ')}`);
  } finally {
    await quit();
    await server.stop();
    await until('the browser to leave its profile', () => {
      try { fs.rmSync(profile, { recursive: true, force: true }); return true; } catch { return false; }
    }, 20000);
  }
  fs.writeFileSync(path.join(out, 'measurements.json'), JSON.stringify(result, null, 2) + '\n');
  console.log(failed ? `${failed} FAILED, ${passed} passed` : `all ${passed} passed`);
  process.exit(failed ? 1 : 0);
})().catch((error) => { console.error('FAILED', error); process.exit(1); });
