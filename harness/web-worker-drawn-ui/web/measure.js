// The site in a headless browser with a new profile, worked with the browser's own mouse,
// keyboard and input method events: the vocabulary of ui-protocol, the counter, the form, and
// every other program of the gallery once. Then first visits, for the times.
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

// The browser chooses its port and writes it into the profile: no clash with another browser.
async function connect(profile) {
  const { webSocketDebuggerUrl, Browser } = await until('the browser', async () => {
    try {
      const [port] = fs.readFileSync(path.join(profile, 'DevToolsActivePort'), 'utf8').split('\n');
      return await (await fetch(`http://127.0.0.1:${port}/json/version`)).json();
    } catch { return null; }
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

async function launch(profile, ...more) {
  const child = spawn(browser, ['--headless=new', '--use-mock-keychain', '--remote-debugging-port=0', `--user-data-dir=${profile}`,
    '--no-first-run', '--no-default-browser-check', ...more, '--window-size=900,720', 'about:blank'], { stdio: 'ignore' });
  const cdp = await connect(profile);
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

async function removeProfile(profile) {
  await until('the browser to leave its profile', () => {
    try { fs.rmSync(profile, { recursive: true, force: true }); return true; } catch { return false; }
  }, 20000);
}

async function sharpScreen() {
  const profile = fs.mkdtempSync(path.join(os.tmpdir(), 'web-worker-drawn-ui-'));
  const server = await start(site, 0);
  const { cdp, quit } = await launch(profile, '--force-device-scale-factor=2');
  try {
    const tab = await openTab(cdp);
    await tab.go(`http://127.0.0.1:${server.port}/`, 'a frame', 'window.results && window.results.firstFrameMs !== null');
    const widths = () => tab.evaluate("[devicePixelRatio, document.getElementById('main').width, document.getElementById('main').getBoundingClientRect().width]");
    const sharp = async () => { const [ratio, pixels, width] = await widths(); return ratio === 2 && pixels === width * 2; };
    // The page's canvas learns its size from the worker a moment after the frame.
    await until('all pixels', sharp, 2000).catch(() => {});
    check('the canvas has all pixels', await sharp(), (await widths()).join(' '));
    await tab.evaluate("document.getElementById('stage').style.width = '30rem'");
    await until('the smaller box', async () => (await widths())[2] === 450 && await sharp(), 2000).catch(() => {});
    check('and in a smaller box', await sharp(), (await widths()).join(' '));
  } finally {
    await quit();
    await server.stop();
    await removeProfile(profile);
  }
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
      try { return await settled(what, `!window.leaving && (${expression})`); } catch (error) {
        error.message += `; the page: ${await evaluate("JSON.stringify([document.getElementById('status')?.textContent, window.results])").catch(String)}`;
        throw error;
      }
    },
    picture: () => settled('a frame', '!window.leaving && window.results && window.results.firstFrameMs !== null'),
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
  const profile = fs.mkdtempSync(path.join(os.tmpdir(), 'web-worker-drawn-ui-'));
  const result = {};
  const server = await start(site, 0);
  const url = `http://127.0.0.1:${server.port}/`;
  const { cdp, quit } = await launch(profile);
  try {
    result.browser = cdp.version;
    console.log(`  ${result.browser}, a new profile`);
    const tab = await openTab(cdp);
    const ready = 'window.results && window.results.firstFrameMs !== null';
    const state = () => tab.evaluate("callLisp('state')");
    const results = () => tab.evaluate('window.results');
    // Until Lisp has nothing more to draw: no new frame for 200 ms.
    const quiet = async () => {
      for (let last = -1; ;) {
        const { frames: now } = await results();
        if (now === last) return now;
        last = now;
        await sleep(200);
      }
    };
    // What ACT changes is drawn: a new frame, and then no more. Seconds, on a slow machine.
    const redrawn = async (act) => {
      const { frames: before } = await results();
      await act();
      await tab.settled('the change to be drawn', `window.results.frames > ${before}`, 10000);
      return quiet();
    };
    const box = () => tab.evaluate("(({ x, y, width, height }) => ({ x, y, width, height }))(document.getElementById('stage').getBoundingClientRect())");
    const mouse = async (type, x, y, more = {}) => {
      const { x: left, y: top } = await box();
      await tab.send('Input.dispatchMouseEvent', { type, x: left + x, y: top + y, ...more });
    };
    const click = async (x, y) => {
      await mouse('mouseMoved', x, y);
      await mouse('mousePressed', x, y, { button: 'left', buttons: 1, clickCount: 1 });
      await mouse('mouseReleased', x, y, { button: 'left', clickCount: 1 });
      await quiet();
    };
    const KEYS = { Tab: 9, Enter: 13, Escape: 27, Backspace: 8, ArrowDown: 40, ArrowLeft: 37, ArrowRight: 39, End: 35, Home: 36 };
    const key = async (name, { modifiers = 0, text } = {}) => {
      const code = name.length === 1 ? `Key${name.toUpperCase()}` : name;
      const what = { key: name, code, windowsVirtualKeyCode: KEYS[name] ?? name.toUpperCase().charCodeAt(0), modifiers };
      await tab.send('Input.dispatchKeyEvent', { type: text ? 'keyDown' : 'rawKeyDown', ...what, ...(text && { text }) });
      await tab.send('Input.dispatchKeyEvent', { type: 'keyUp', ...what });
      await quiet();
    };
    const type = async (text) => { for (const c of text) await key(c, { text: c }); };
    const CTRL = 2; const SHIFT = 8; const META = 4;
    const command = process.platform === 'darwin' ? META : CTRL;
    const show = async (program) => {
      const before = (await results()).frames;
      await tab.evaluate(`showProgram('${program}')`);
      await tab.settled(`${program} to show`, `window.results.frames > 0 && callLisp('state').then((s) => s.live && s.frames > 0)`);
      await quiet();
      return before;
    };
    const focus = () => tab.evaluate('(() => { const e = document.activeElement; return { tag: e.tagName, id: e.id, type: e.type ?? null, left: e.style.left, top: e.style.top }; })()');

    console.log('the vocabulary of ui-protocol, drawn');
    const before = server.log.length;
    await tab.go(url, 'a frame', ready);
    await quiet();
    check('requests that failed', server.log.slice(before).filter((r) => r.status >= 400 && r.name !== 'favicon.ico').length === 0);
    const look = await tab.evaluate("(() => { const c = document.getElementById('main'), b = c.getBoundingClientRect(); return { width: c.width, height: c.height, box: [b.width, b.height], ratio: devicePixelRatio }; })()");
    check('the canvas has the pixels of its box', look.width === Math.round(look.box[0] * look.ratio) && look.height === Math.round(look.box[1] * look.ratio), JSON.stringify(look));
    const first = await tab.screenshot();
    await tab.shoot(16, 'ui-protocol widgets, laid out and drawn by Lisp in a web worker');
    await tab.evaluate("document.getElementById('stage').focus()");
    for (let i = 0; i < 4; i++) { await key('Tab'); await tab.shoot(3, 'Tab moves the focus inside the canvas'); }
    check('Tab: another picture', !(await tab.screenshot()).equals(first));

    console.log('the counter: mouse and keys');
    await show('counter');
    const start0 = await state();
    await tab.evaluate("document.getElementById('stage').focus()");
    await quiet();
    await tab.shoot(6, 'The counter: a program that knows nothing of a browser');
    for (let i = 0; i < 3; i++) { await key('Enter'); await tab.shoot(4, 'Enter presses the button with the focus'); }
    const counted = await state();
    check('Enter counts', counted.model !== start0.model, `${start0.model} became ${counted.model}`);
    await redrawn(() => click(38, 109)); await tab.shoot(4, 'and the mouse');
    check('a click on the other button counts down', (await state()).model === '2', (await state()).model);

    console.log('the form: typing, an input method, copy and paste, Tab');
    await show('form');
    await redrawn(() => click(300, 76));
    await key('7', { text: '7' });
    check('a click into a field gives it the focus', /AGE 7 /.test((await state()).model), (await state()).model);
    await key('Backspace');
    await show('form');
    await tab.evaluate("document.getElementById('stage').focus()");
    await quiet();
    for (let i = 0; i < 6 && !['TEXTAREA', 'INPUT'].includes((await focus()).tag); i++) await key('Tab');
    const field = await focus();
    check('a text field has the focus: the page has one over the caret', field.tag === 'TEXTAREA' && parseFloat(field.left) > 0, JSON.stringify(field));
    await key('a', { modifiers: command }); await key('Backspace');
    for (const c of 'Ada') { await key(c, { text: c }); await tab.shoot(3, 'Typing: the page sends text, Lisp draws it'); }
    check('typed text', (await state()).model.includes('Ada'));
    await tab.send('Input.imeSetComposition', { text: 'にほ', selectionStart: 2, selectionEnd: 2 });
    await quiet();
    check('a composition is shown and not in the model', !(await state()).model.includes('にほ'));
    await tab.shoot(8, 'An input method: the composition is drawn in the field');
    await tab.send('Input.insertText', { text: '日本' });
    await quiet();
    check('and its text is, when it is done', (await state()).model.includes('Ada日本'), (await state()).model.slice(0, 120));
    await tab.shoot(6, 'and committed');
    await cdp.send('Browser.grantPermissions', { origin: url.slice(0, -1), permissions: ['clipboardReadWrite', 'clipboardSanitizedWrite'] }).catch(() => {});
    await key('a', { modifiers: command }); await key('c', { modifiers: command });
    await sleep(100);
    const copied = await tab.evaluate('navigator.clipboard.readText()').catch((e) => String(e));
    check('copied to the system', copied === 'Ada日本', copied);
    await key('End');
    await tab.evaluate(`(() => { const data = new DataTransfer(); data.setData('text/plain', ' Lovelace'); document.activeElement.dispatchEvent(new ClipboardEvent('paste', { clipboardData: data, bubbles: true, cancelable: true })); })()`);
    await quiet();
    check('pasted', (await state()).model.includes('Ada日本 Lovelace'), (await state()).model.slice(0, 120));
    let steps = 0;
    while ((await focus()).id !== 'after' && steps < 40) { await key('Tab'); steps++; }
    check('Tab leaves the canvas after the last widget', (await focus()).id === 'after', `after ${steps} times`);
    await key('Tab', { modifiers: SHIFT });
    check('and Shift+Tab comes back', await tab.evaluate("document.getElementById('stage').contains(document.activeElement)"));

    const soon = (expression) => tab.settled('it', expression, 2000).catch(() => false);
    console.log('the page changes');
    await show('vocabulary');
    const light = await tab.screenshot();
    await redrawn(() => tab.evaluate("document.getElementById('stage').style.width = '30rem'"));
    check('a smaller box: laid out again', await soon("document.getElementById('main').width === Math.round(document.getElementById('main').getBoundingClientRect().width * devicePixelRatio)"));
    await tab.shoot(8, 'A smaller box: Lisp lays the widgets out again');
    await redrawn(() => tab.evaluate("document.getElementById('stage').style.width = ''"));
    const scheme = (features) => redrawn(() => tab.send('Emulation.setEmulatedMedia', { features }));
    await scheme([{ name: 'prefers-color-scheme', value: 'dark' }]);
    check('the dark scheme: another picture', !(await tab.screenshot()).equals(light));
    await tab.shoot(10, 'The dark scheme of the system');
    const { width, height } = await box();
    const scrolled = await tab.screenshot();
    await mouse('mouseWheel', width / 2, height / 2, { deltaX: 0, deltaY: 200 });
    await sleep(100); await quiet();
    check('the wheel scrolls inside the canvas, not the page', !(await tab.screenshot()).equals(scrolled) && await tab.evaluate('scrollY === 0'));
    await tab.shoot(8, 'The wheel scrolls inside the canvas');
    await scheme([]);

    console.log('nothing is drawn when nothing happens');
    const idle = await state();
    await sleep(1000);
    const later = await state();
    check('no frame in a second', later.frames === idle.frames, `${later.turns - idle.turns} turns of the loop`);

    console.log('many moves of the mouse, fast');
    const [moves, sent] = await tab.evaluate(`(async () => {
      const old = worker.postMessage.bind(worker);
      let sent = 0;
      worker.postMessage = (...a) => { sent++; old(...a); };
      const stage = document.getElementById('stage'), { left, top } = stage.getBoundingClientRect();
      for (let i = 0; i < 300; i++) {
        stage.dispatchEvent(new PointerEvent('pointermove', { clientX: left + 20 + i, clientY: top + 40 + i, isPrimary: true, bubbles: true }));
        if (i % 10 === 9) await new Promise((done) => setTimeout(done, 4));
      }
      await new Promise((done) => setTimeout(done, 200));
      worker.postMessage = old;
      return [300, sent];
    })()`);
    await quiet();
    check('moves are merged', sent > 0 && sent < 60, `${moves} moves, ${sent} messages`);

    console.log('every program of the gallery');
    const names = await tab.evaluate("callLisp('programs')");
    const shown = [];
    for (const name of names) {
      await show(name);
      const now = await state();
      const errors = (await results()).errors;
      if (now.live && now.frames > 0 && !errors.length) shown.push(name); else console.log(`  FAIL ${name}: ${JSON.stringify(errors)}`);
      await tab.shoot(4, `The gallery: ${name}`);
    }
    check('all of them start and draw', shown.length === names.length, shown.join(' '));

    console.log('refusals');
    const refusals = await tab.evaluate("callLisp('refusals')");
    for (const text of refusals) console.log(`    ${text}`);
    check('a malformed event and what a browser cannot do are conditions', /malformed-page-event/.test(refusals[0]) && /html-host-unsupported/.test(refusals[1]) && /goes on/.test(refusals[2]));

    console.log('times');
    result.latency = {};
    const times = {
      counter: ['counter', () => key('Enter')],
      form: ['form', (i) => type('abcdefghij'[i % 10])],
      vocabulary: ['vocabulary', (i) => key('Tab', { modifiers: i % 12 < 6 ? 0 : SHIFT })],
      scheme: ['vocabulary', (i) => scheme(i % 2 ? [] : [{ name: 'prefers-color-scheme', value: 'dark' }])],
      width: ['vocabulary', (i) => redrawn(() => tab.evaluate(`document.getElementById('stage').style.width = '${i % 2 ? '' : `${30 - i / 2}rem`}'`))],
    };
    for (const [name, [program, act]] of Object.entries(times)) {
      await show(program);
      await tab.evaluate("document.getElementById('stage').focus()");
      await quiet();
      await tab.evaluate('window.results.latencies.length = 0');
      for (let i = 0; i < 30; i++) {
        await act(i);
        if ((await focus()).id === 'after') { await tab.evaluate("document.getElementById('stage').focus()"); await quiet(); }
      }
      const { latencies } = await results();
      result.latency[name] = { medianMs: Number(median(latencies).toFixed(1)), worstMs: Number(Math.max(...latencies).toFixed(1)), frames: latencies.length };
      console.log(`  ${name}: from the input to the frame ${result.latency[name].medianMs} ms (median of ${latencies.length}), at worst ${result.latency[name].worstMs} ms`);
    }
    await tab.evaluate('worker.postMessage({ memory: true })');
    result.memoryMiB = await tab.settled('the memory', 'window.results.memoryMiB');
    const { errors } = await results();
    check('no error in the page', errors.length === 0, errors.join('; '));
    await tab.close();

    const visits = [];
    let download = null;
    for (let i = 0; i < RUNS; i++) {
      const { browserContextId } = await cdp.send('Target.createBrowserContext');
      const visit = await openTab(cdp, browserContextId);
      const from = server.log.length;
      await visit.go(`${url}?program=${i < RUNS ? 'vocabulary' : ''}`, 'a frame', ready);
      visits.push(await visit.results());
      const ok = server.log.slice(from).filter((r) => r.status === 200);
      download ??= { files: ok.length, bytes: ok.reduce((sum, r) => sum + r.bytes, 0), names: ok.map((r) => r.name) };
      await cdp.send('Target.disposeBrowserContext', { browserContextId });
    }
    result.firstVisit = { firstFrameMs: Math.round(median(visits.map((r) => r.firstFrameMs))), bootMs: Math.round(median(visits.map((r) => r.bootMs))) };
    result.download = download;
    console.log(`  first frame ${result.firstVisit.firstFrameMs} ms after the page started (median of ${RUNS} first visits, the vocabulary); the world boots in ${result.firstVisit.bootMs} ms`);
    console.log(`  download ${download.bytes} bytes in ${download.files} files (brotli): ${download.names.join(' ')}`);
    console.log(`  WebAssembly memory ${result.memoryMiB} MiB`);
  } finally {
    await quit();
    await server.stop();
    await removeProfile(profile);
  }
  console.log('a screen with two pixels a unit');
  // A browser of its own: the emulation of the developer tools leaves the pixels of the real screen.
  await sharpScreen();
  fs.writeFileSync(path.join(out, 'measurements.json'), JSON.stringify(result, null, 2) + '\n');
  console.log(failed ? `${failed} FAILED, ${passed} passed` : `all ${passed} passed`);
  process.exit(failed ? 1 : 0);
})().catch((error) => { console.error('FAILED', error); process.exit(1); });
