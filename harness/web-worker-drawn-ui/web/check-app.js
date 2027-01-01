// Use the packaged page in a headless browser with a new profile: the first visit, every
// program, typing, the dark scheme, a start with the server stopped, a telephone and its
// taps, and a start that fails. The server answers as GitHub Pages does, below /site/.
//   node --experimental-websocket web/check-app.js PACKAGE_DIR OUT_DIR BROWSER_EXE
// Writes pictures to OUT_DIR/app/ and more frames to OUT_DIR/frames/. Exit 1 when a check fails.
'use strict';
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { sleep, until, launch, openTab } = require('../../web-worker-pwa/web/drive.js');
const { BASE, serve } = require('../../web-worker-pwa/web/pages-host.js');

const [site, out] = process.argv.slice(2, 4).map((name) => path.resolve(name));
const browser = process.argv[4];
const pictures = path.join(out, 'app');
const frames = path.join(out, 'frames'); // of the video: these follow those of measure.js
const KEYS = { Tab: 9, Enter: 13, Backspace: 8 };
let passed = 0;
let failed = 0;
let frame = 0;

function check(name, got, want = true) {
  const ok = JSON.stringify(got) === JSON.stringify(want);
  if (ok) passed++; else failed++;
  console.log(`  ${ok ? 'ok  ' : 'FAIL'} ${name}${ok && want === true ? '' : `: ${JSON.stringify(got)}`}${ok ? '' : ` wanted ${JSON.stringify(want)}`}`);
}

// Before the page's own scripts: how much its parts move while it loads, and what it says.
const WATCH = `
  window.moved = 0;
  new PerformanceObserver((list) => { for (const entry of list.getEntries()) window.moved += entry.value; }).observe({ type: 'layout-shift', buffered: true });
  window.said = [];
  document.addEventListener('DOMContentLoaded', () => {
    const status = document.getElementById('status');
    const note = () => { if (window.said.at(-1) !== status.textContent) window.said.push(status.textContent); };
    note();
    new MutationObserver(note).observe(status, { childList: true });
    window.boxAtFirst = JSON.stringify(document.getElementById('stage').getBoundingClientRect());
  });`;

// A browser with a new profile and one tab, for WORK.
async function visit(options, work) {
  const profile = fs.mkdtempSync(path.join(os.tmpdir(), 'web-worker-drawn-ui-'));
  const { cdp, quit } = await launch(browser, profile, options);
  try {
    const tab = await openTab(cdp);
    await tab.send('Page.addScriptToEvaluateOnNewDocument', { source: WATCH });
    await work(page(tab, cdp), cdp);
  } finally {
    await quit();
    await until('the browser to leave its profile', () => {
      try { fs.rmSync(profile, { recursive: true, force: true }); return true; } catch { return false; }
    });
  }
}

// What a person does, and what Lisp and the page say.
function page(tab, cdp) {
  const q = tab.evaluate;
  const drawn = () => q('window.results.frames');
  // Until Lisp has nothing more to draw.
  const quiet = async () => { for (let last = -1, now; (now = await drawn()) !== last; last = now) await sleep(200); };
  const started = async () => { await tab.settled('the first frame', '!window.leaving && window.results?.firstFrameMs && window.results.frames > 0'); await quiet(); };
  const go = async (method, params) => { await q('window.leaving = true'); await tab.send(method, params); await started(); };
  const model = async () => (await q("lisp.call('state')")).model;
  const at = async (x, y) => { const box = await q("(({ x, y }) => ({ x, y }))(document.getElementById('stage').getBoundingClientRect())"); return { x: box.x + x, y: box.y + y }; };
  const key = async (name, { modifiers = 0 } = {}) => {
    const text = name.length === 1 ? { text: name } : {};
    for (const type of [text.text ? 'keyDown' : 'rawKeyDown', 'keyUp']) {
      await tab.send('Input.dispatchKeyEvent', { type, key: name, windowsVirtualKeyCode: KEYS[name] ?? name.toUpperCase().charCodeAt(0), modifiers, ...(type === 'keyDown' ? text : {}) });
    }
    await quiet();
  };
  return {
    ...tab, cdp, q, quiet, started, go, model, key,
    type: async (text) => { for (const c of text) await key(c); },
    show: async (name) => { await q(`showProgram('${name}')`); await tab.settled(name, 'window.results.frames > 0'); await quiet(); },
    click: async (x, y) => {
      const point = await at(x, y);
      await tab.send('Input.dispatchMouseEvent', { type: 'mouseMoved', ...point });
      for (const type of ['mousePressed', 'mouseReleased']) await tab.send('Input.dispatchMouseEvent', { type, ...point, button: 'left', clickCount: 1 });
      await quiet();
    },
    tap: async (x, y) => {
      await tab.send('Input.dispatchTouchEvent', { type: 'touchStart', touchPoints: [await at(x, y)] });
      await sleep(60);
      await tab.send('Input.dispatchTouchEvent', { type: 'touchEnd', touchPoints: [] });
      await sleep(100); await quiet();
    },
    // A finger from one place to another, in page coordinates.
    drag: async (from, to) => {
      await tab.send('Input.dispatchTouchEvent', { type: 'touchStart', touchPoints: [from] });
      for (let i = 1; i <= 10; i++) {
        await tab.send('Input.dispatchTouchEvent', { type: 'touchMove', touchPoints: [{ x: from.x + (to.x - from.x) * i / 10, y: from.y + (to.y - from.y) * i / 10 }] });
        await sleep(16);
      }
      await tab.send('Input.dispatchTouchEvent', { type: 'touchEnd', touchPoints: [] });
      await sleep(300); await quiet();
    },
    at,
    focused: () => q("(({ tagName, id }) => id || tagName)(document.activeElement)"),
    picture: async (name) => {
      const png = Buffer.from((await tab.send('Page.captureScreenshot', { format: 'png' })).data, 'base64');
      if (name) fs.writeFileSync(path.join(pictures, `${name}.png`), png);
      return png;
    },
    // COUNT frames of the video, with a caption that is not part of the page.
    shoot: async (count, caption) => {
      await q(`(() => {
        const bar = document.createElement('div');
        bar.id = 'caption';
        bar.style = 'position:fixed;left:0;right:0;bottom:0;padding:.6rem 1rem;background:#1b1f24;color:#fff;text-align:center;font:16px system-ui';
        bar.textContent = ${JSON.stringify(caption)};
        document.body.append(bar);
      })()`);
      const { data } = await tab.send('Page.captureScreenshot', { format: 'png' });
      await q("document.getElementById('caption').remove()");
      for (let i = 0; i < count; i++) fs.writeFileSync(path.join(frames, `f${String(frame++).padStart(4, '0')}.png`), Buffer.from(data, 'base64'));
    },
  };
}

(async () => {
  fs.rmSync(pictures, { recursive: true, force: true });
  fs.mkdirSync(pictures, { recursive: true });
  fs.mkdirSync(frames, { recursive: true });
  frame = fs.readdirSync(frames).length;
  const server = await serve(site);
  const url = `${server.origin}${BASE}`;
  const times = {};
  let running = true;

  await visit(['--window-size=900,720'], async (p, cdp) => {
    console.log(`the first visit, ${cdp.version}, a new profile, below ${BASE}`);
    await p.go('Page.navigate', { url });
    times['first visit'] = (await p.results()).firstFrameMs;
    check('it says that it loads, and then no more', await p.q("said[0].startsWith('Starting Lisp') && said.at(-1) === ''"));
    check('nothing moved while it loaded', await p.q("[moved, boxAtFirst === JSON.stringify(document.getElementById('stage').getBoundingClientRect())]"), [0, true]);
    await p.q('navigator.serviceWorker.ready.then(() => true)');
    check('requests that failed', server.log.filter((r) => r.status >= 400).map((r) => r.name), []);
    const sent = server.log.filter((r) => r.status === 200);
    const first = new Map(sent.map((r) => [r.name, r.bytes]));
    console.log(`  sent: ${first.size} files, ${[...first.values()].reduce((sum, bytes) => sum + bytes, 0)} bytes`);
    check('what the browser has against installing it', (await p.send('Page.getInstallabilityErrors')).installabilityErrors.map((e) => e.errorId), []);
    await p.shoot(12, 'The same as a page to install: no server behind it');

    console.log('every program');
    const names = await p.q("lisp.call('programs')");
    const shown = [];
    for (const name of names) {
      await p.show(name);
      const blank = await p.q("document.getElementById('status').textContent !== ''");
      if ((await p.q("lisp.call('state')")).live && !blank && !(await p.results()).errors.length) shown.push(name);
      await p.picture(name);
    }
    check('all of them start and draw', shown, names);
    await p.q("(() => { const s = document.getElementById('program'); s.value = 'counter'; s.dispatchEvent(new Event('change')); })()");
    await until('the counter', async () => (await p.model()) === '0');
    check('chosen from the list', await p.model(), '0');
    await p.go('Page.navigate', { url: `${url}?program=todo` });
    check('?program=todo', await p.q("document.getElementById('program').value"), 'todo');

    console.log('keys');
    await p.show('form');
    await p.q("document.getElementById('stage').focus()");
    await p.quiet();
    await p.type('Ada');
    check('typed text', /NAME Ada /.test(await p.model()));
    let steps = 0;
    while ((await p.focused()) !== 'A' && steps < 20) { await p.key('Tab'); steps++; }
    check('Tab leaves the box for the next link', (await p.focused()) === 'A');

    console.log('a program that ends');
    await p.q("lisp.call('end')");
    await p.settled('the end', "document.getElementById('status').textContent === 'The program has ended.'");
    await p.q("document.getElementById('again').click()");
    await p.settled('the form', "window.results.frames > 0 && document.getElementById('again').hidden");
    check('starts again', /NAME  AGE/.test(await p.model()));

    console.log('the dark scheme');
    await p.quiet();
    const light = await p.picture('light');
    await p.send('Emulation.setEmulatedMedia', { features: [{ name: 'prefers-color-scheme', value: 'dark' }] });
    await sleep(1000); await p.quiet();
    check('another picture', !(await p.picture('dark')).equals(light));
    await p.send('Emulation.setEmulatedMedia', { features: [] });

    console.log('a second tab');
    const two = await openTab(cdp);
    await two.send('Page.navigate', { url });
    await two.settled('its first frame', 'window.results?.firstFrameMs');
    times['a second tab'] = (await two.results()).firstFrameMs;
    check('draws too', (await two.results()).errors, []);
    await two.close();
    await p.send('Page.bringToFront');

    console.log('with the server stopped');
    await p.go('Page.navigate', { url });
    await server.stop();
    running = false;
    await p.go('Page.reload');
    times['server stopped'] = (await p.results()).firstFrameMs;
    check('it starts from the cache', (await p.results()).fromCache);
    await p.q("document.getElementById('stage').focus()");
    await p.quiet();
    await p.type('offline');
    check('and works', /NAME offline /.test(await p.model()));
    await p.shoot(14, 'The server is stopped: it starts from the cache of the browser');
    check('errors in the page', (await p.results()).errors, []);
  });

  const again = await serve(site);
  await visit(['--force-device-scale-factor=2'], async (p) => {
    console.log('a telephone: 390 by 664, two pixels a unit, touch');
    await p.send('Emulation.setDeviceMetricsOverride', { width: 390, height: 664, deviceScaleFactor: 2, mobile: true });
    await p.send('Emulation.setTouchEmulationEnabled', { enabled: true, maxTouchPoints: 5 });
    await p.go('Page.navigate', { url: `${again.origin}${BASE}` });
    await p.picture('phone');
    check('nothing is wider than the screen', await p.q('[innerWidth, document.documentElement.scrollWidth]'), [390, 390]);
    check('nothing moved while it loaded', await p.q('moved'), 0);
    check('the canvas has all pixels', await p.q("(({ width, height, clientWidth, clientHeight }) => width === 2 * clientWidth && height === 2 * clientHeight)(document.getElementById('main'))"));
    await p.q("document.getElementById('stage').scrollIntoView()");
    const touch = 'On a telephone: taps work as clicks';
    await p.tap(205, 34);
    check('a tap into a field: the page has a field for the keyboard', await p.focused(), 'TEXTAREA');
    await p.send('Input.insertText', { text: 'Ada' }); await p.quiet();
    await p.key('Backspace');
    await p.tap(322, 67); await p.shoot(6, touch);
    await p.tap(82, 110);
    await p.tap(205, 145); await p.shoot(8, touch);
    await p.tap(205, 208);
    check('typing, an arrow, a check box, a dropdown', await p.model(), '(NAME Ad AGE 1 NEWS T COLOR green SAVED NIL)');
    await p.tap(48, 186); await p.shoot(10, touch);
    check('a button', /SAVED \(NAME Ad AGE 1 NEWS on COLOR green\)/.test(await p.model()));
    await p.show('browser');
    await p.tap(113, 35);
    check('a tab', /TAB about/.test(await p.model()));
    await p.show('selection');
    await p.tap(60, 56);
    check('a list', /PICKED \(a\)/.test(await p.model()));
    await p.show('catalog');
    await p.tap(60, 186);
    await p.drag(await p.at(200, 400), await p.at(200, 100));
    console.log(`  a finger that drags the long list: ${await p.model()}, and the page is at ${await p.q('scrollY')}`);
    await p.drag(await p.at(355, 12), await p.at(355, 200));
    const offset = Number(/OFFSET (\d+) PICKED 3/.exec(await p.model())?.[1]);
    check('its scroll bar', offset > 100);
    await p.shoot(8, 'The scroll bar follows the finger. Dragging the list itself does not scroll it yet');
    await p.q('scrollTo(0, 0)');
    await p.drag({ x: 200, y: 120 }, { x: 200, y: 20 });
    check('above the box a finger scrolls the page', await p.q('scrollY > 50'));
    check('errors in the page', (await p.results()).errors, []);
  });
  await again.stop();

  console.log('a start that fails: the world is missing');
  const broken = fs.mkdtempSync(path.join(os.tmpdir(), 'web-worker-drawn-ui-'));
  fs.cpSync(site, broken, { recursive: true });
  fs.rmSync(path.join(broken, 'app.mir.gz'));
  const bad = await serve(broken);
  await visit(['--window-size=900,720'], async (p) => {
    await p.send('Page.navigate', { url: `${bad.origin}${BASE}` });
    await p.settled('the error', "document.querySelector('.pwa-problem') && window.results.errors.length");
    const [alert, status] = await p.q("[document.querySelector('.pwa-problem').textContent, document.getElementById('status').textContent]");
    console.log(`  the page: ${alert}`);
    check('it says so, above and in the box', [alert, status].every((text) => text.includes('app.mir.gz: HTTP 404')));
    await p.picture('failed');
  });
  await bad.stop();
  fs.rmSync(broken, { recursive: true });

  for (const [name, ms] of Object.entries(times)) console.log(`  first frame, ${name}: ${ms.toFixed(0)} ms after the page started`);
  if (running) await server.stop();
  console.log(failed ? `${failed} FAILED, ${passed} passed` : `all ${passed} passed`);
  process.exit(failed ? 1 : 0);
})().catch((error) => { console.error('FAILED', error); process.exit(1); });
