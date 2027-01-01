// Use the packaged REPL in a headless browser as a person would: type, press Enter and the
// arrow keys, choose restarts, end an evaluation that does not end, start with the server
// stopped. Check what the page shows, measure, take the frames of the video.
//   node web/check.js PACKAGE_DIR OUT_DIR
// The browser is $BROWSER, with a new profile. The server answers as GitHub Pages does, below
// /site/. Exit 1 when a check fails.
'use strict';
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { EDGE, sleep, check, until, launch, openTab, failures } = require('../../web-worker-pwa/web/drive.js');
const { BASE, serve } = require('../../web-worker-pwa/web/pages-host.js');

const [site, out] = process.argv.slice(2, 4).map((name) => path.resolve(name));
const frames = path.join(out, 'frames');
const RUNS = 9;
const median = (all) => [...all].sort((a, b) => a - b)[all.length >> 1];
let frame = 0;

(async () => {
  fs.rmSync(frames, { recursive: true, force: true });
  fs.mkdirSync(frames, { recursive: true });
  const profile = fs.mkdtempSync(path.join(os.tmpdir(), 'web-worker-repl-'));
  const server = await serve(site);
  const url = `${server.origin}${BASE}`;
  const { cdp, quit } = await launch(process.env.BROWSER || EDGE, profile);
  const times = {};
  let running = true;
  let tabNow = null;
  try {
    const tab = tabNow = await openTab(cdp);
    const q = (js) => tab.evaluate(js);
    const started = () => tab.settled('the start', '!window.leaving && window.results?.treeMs && window.results.readyMs && document.activeElement?.dataset.form !== undefined');
    const go = async (method, params) => { await q('window.leaving = true'); await tab.send(method, params); await started(); return tab.results(); };
    const key = async (name, code) => {
      for (const type of ['keyDown', 'keyUp']) {
        await tab.send('Input.dispatchKeyEvent', { type, key: name, code: name, windowsVirtualKeyCode: code, ...(name === 'Enter' && type === 'keyDown' ? { text: '\r' } : {}) });
      }
    };
    const shoot = async (count, caption) => {
      await q(`(() => {
        let bar = document.getElementById('caption');
        if (!bar) {
          bar = document.createElement('div');
          bar.id = 'caption';
          bar.style = 'flex:none;margin:0 -.6rem -.6rem;padding:.5rem 1rem;background:#1b1f24;color:#fff;text-align:center';
          document.body.append(bar);
        }
        bar.textContent = ${JSON.stringify(caption)};
        const list = document.querySelector('.ui-item-list');
        if (list) list.scrollTop = list.scrollHeight;
      })()`);
      const { data } = await tab.send('Page.captureScreenshot', { format: 'png' });
      for (let i = 0; i < count; i++) fs.writeFileSync(path.join(frames, `f${String(frame++).padStart(4, '0')}.png`), Buffer.from(data, 'base64'));
    };
    const status = () => q("[...document.querySelectorAll('.ui-body > .ui-text')].at(-1).textContent");
    const field = () => q("document.querySelector('input[data-form]').value");
    const last = () => q("[...document.querySelectorAll('.ui-item-list > .ui-stack')].at(-1)?.innerText.split('\\n') ?? []");
    const settledAs = (start) => until(`the status ${start}`, async () => (await status()).startsWith(start));
    const type = async (text, caption) => {
      for (let i = 0; i < text.length; i += 4) {
        await tab.send('Input.insertText', { text: text.slice(i, i + 4) });
        if (caption) await shoot(1, caption);
      }
    };
    const enter = async (text, caption, then = 'Ready.') => {
      await type(text, caption);
      const before = await q("document.querySelectorAll('.ui-item-list > .ui-stack').length");
      await key('Enter', 13);
      if (then) {
        // A form that does not end is no entry.
        if (!then.startsWith('The form')) await tab.settled('the entry', `document.querySelectorAll('.ui-item-list > .ui-stack').length > ${before}`);
        await settledAs(then);
      }
      return then ? last() : null;
    };
    const buttons = () => q("[...document.querySelectorAll('.ui-stack:has(> .ui-heading) .ui-button')].map((b) => b.textContent)");
    const press = (start) => q(`[...document.querySelectorAll('button')].find((b) => b.textContent.startsWith(${JSON.stringify(start)})).click()`);
    const starts = async () => {
      const all = [];
      for (let i = 0; i < RUNS; i++) all.push(await go('Page.reload'));
      return { treeMs: Math.round(median(all.map((r) => r.treeMs))), readyMs: Math.round(median(all.map((r) => r.readyMs))) };
    };

    console.log(`1. the first visit, ${cdp.version}, a new profile`);
    const first = await go('Page.navigate', { url });
    times['first visit'] = { treeMs: Math.round(first.treeMs), readyMs: Math.round(first.readyMs) };
    console.log(`  ${first.lisp}, ${first.memoryMiB.toFixed(1)} MiB of WebAssembly memory`);
    await q('navigator.serviceWorker.ready.then(() => true)');
    check('requests that failed', server.log.filter((r) => r.status >= 400).map((r) => r.name), []);
    const sent = server.log.filter((r) => r.status === 200);
    console.log(`  sent: ${new Set(sent.map((r) => r.name)).size} files, ${sent.reduce((sum, r) => sum + r.bytes, 0)} bytes`);
    check('what the browser has against installing it', (await tab.send('Page.getInstallabilityErrors')).installabilityErrors.map((e) => e.errorId), []);
    await shoot(10, 'A Common Lisp image in this browser tab');

    console.log('2. forms, and the history');
    const caption = 'Lisp runs in a web worker. There is no server behind the page';
    check('a definition', await enter('(defun fib (n) (if (< n 2) n (+ (fib (- n 1)) (fib (- n 2)))))', caption), ['CL-USER> (defun fib (n) (if (< n 2) n (+ (fib (- n 1)) (fib (- n 2)))))', '=> FIB']);
    await shoot(6, caption);
    check('it is there in the next form', await enter('(fib 15)', caption), ['CL-USER> (fib 15)', '=> 610']);
    await shoot(6, caption);
    check('printed output', (await enter('(dotimes (i 3) (format t "~d squared is ~d~%" i (* i i)))', caption)).slice(1).filter(Boolean), ['0 squared is 0', '1 squared is 1', '2 squared is 4', '=> NIL']);
    await shoot(8, 'What a form prints is shown above its values');
    await key('ArrowUp', 38); await key('ArrowUp', 38);
    await until('the history', async () => (await field()) === '(fib 15)');
    await shoot(8, 'The arrow keys go through the history');
    await key('ArrowDown', 40); await key('ArrowDown', 40);
    await until('the empty field', async () => (await field()) === '');
    await enter('(list :a', null, 'The form does not end');
    check('a form over two lines', await enter(':b)', null), ['CL-USER> (list :a', ':b)', '=> (:A :B)']);

    console.log('3. an error, and its restarts');
    const debug = 'The debugger: the failed form waits, its restarts are buttons';
    await enter('(defun price (item) (restart-case (error "No price for ~a." item) (use-value (v) :report "Use this price." v)))', debug);
    await enter('(* 3 (price :tea))', debug, 'Stopped at level 1');
    console.log(`  the buttons: ${JSON.stringify(await buttons())}`);
    check('the entry', (await last()).slice(1), ['SIMPLE-ERROR, debugger level 1', 'No price for TEA.']);
    await shoot(16, debug);
    check('a form in the meantime', (await enter('(fib 10)', 'More forms can be evaluated meanwhile', 'Stopped at level 1')).at(-1), '=> 55');
    await q("document.querySelector('.ui-stack:has(> .ui-heading) input').focus()");
    await type('(* 2 7)', 'USE-VALUE takes the value of a form');
    await tab.settled('USE-VALUE', "!document.querySelector('.ui-stack:has(> .ui-heading) .ui-button').disabled");
    await shoot(6, 'USE-VALUE takes the value of a form');
    await press('USE-VALUE');
    await settledAs('Ready.');
    check('3 times 14', await q("[...document.querySelectorAll('.ui-item-list > .ui-stack')].at(-2).innerText.split('\\n').slice(-2)"), ['restart USE-VALUE', '=> 42']);
    await shoot(14, 'The form went on where it had stopped');
    await enter('(no-such-function)', null, 'Stopped at level 1');
    console.log(`  an undefined function: ${JSON.stringify(await buttons())}`);
    await press('ABORT');
    await settledAs('Ready.');

    console.log('4. a form that does not end');
    await q("document.querySelector('input[data-form]').focus()");
    const loop = '(loop) never ends, and Lisp cannot be interrupted';
    await enter('(loop)', loop, null);
    await tab.settled('the bar', "!document.getElementById('busy').hidden");
    console.log(`  after ${await q("(performance.now() - since).toFixed(0)")} ms the page says: ${await q("document.querySelector('#busy span').textContent")}`);
    for (let i = 0; i < 4; i++) { await shoot(6, loop); await sleep(600); }
    await q('window.leaving = true');
    const pressed = Date.now();
    await press('Stop it');
    await started();
    console.log(`  a new world ${Date.now() - pressed} ms after the button was pressed`);
    check('it says so', (await last())[0] === 'CL-USER> (loop)' && (await last())[1].includes('This is a new world'), true);
    await shoot(18, 'The page ends the worker and starts a new world');
    await key('ArrowUp', 38); await key('ArrowUp', 38);
    check('the history is still there', await until('the history', async () => (await field()) === '(no-such-function)'), true);
    await q("document.querySelector('input[data-form]').select()");
    await enter('(fib 10)', null, 'Stopped at level 1');
    check('the definitions are not', (await last()).slice(1, 2), ['UNDEFINED-FUNCTION, debugger level 1']);
    await shoot(14, 'The history is kept in the browser. The definitions are gone');

    console.log('5. starts from the cache, and with the server stopped');
    await go('Page.reload');
    check('from the cache', (await tab.results()).fromCache, true);
    times['from the cache'] = await starts();
    await server.stop();
    running = false;
    times['server stopped'] = await starts();
    check('it evaluates', await enter('(lisp-implementation-type)', 'The server is stopped: it starts from the cache'), ['CL-USER> (lisp-implementation-type)', '=> "Miser"']);
    await shoot(18, 'The server is stopped: it starts from the cache');

    console.log('6. the time from Enter to the drawn value');
    const costs = [];
    for (let i = 0; i < 40; i++) {
      costs.push(await q(`new Promise((resolve) => {
        const input = document.querySelector('input[data-form]');
        input.value = '(list ${i})';
        input.dispatchEvent(new Event('input', { bubbles: true }));
        setTimeout(() => {
          const t = performance.now();
          input.dispatchEvent(new KeyboardEvent('keydown', { key: 'Enter', bubbles: true }));
          (function wait() {
            if ([...document.querySelectorAll('.ui-item-list > .ui-stack')].at(-1).textContent.endsWith('=> (${i})')) resolve(performance.now() - t);
            else setTimeout(wait, 0);
          })();
        }, 100);
      })`));
    }
    console.log(`  median ${median(costs.slice(0, 10)).toFixed(0)} ms for the first 10 forms, ${median(costs.slice(-10)).toFixed(0)} ms for the last 10 of 40`);

    console.log('7. on a telephone');
    await tab.send('Emulation.setDeviceMetricsOverride', { width: 390, height: 664, deviceScaleFactor: 2, mobile: true });
    await go('Page.reload');
    await enter('(car 42)', null, 'Stopped at level 1');
    check('nothing is wider than the screen', await q('document.documentElement.scrollWidth <= innerWidth'), true);
    check('the field is on the screen', await q("document.querySelector('input[data-form]').getBoundingClientRect().bottom < innerHeight"), true);
    check('no field for a value that no restart takes', await q("document.querySelector('.ui-stack:has(> .ui-heading) input').offsetParent === null"), true);
    await press('ABORT');
    await settledAs('Ready.');
    await enter('no-such-variable', null, 'Stopped at level 1');
    const { data } = await tab.send('Page.captureScreenshot', { format: 'png' });
    fs.writeFileSync(path.join(out, 'telephone.png'), Buffer.from(data, 'base64'));

    console.log(`start times, ms from the navigation (median of ${RUNS}, but one first visit)`);
    for (const [name, { treeMs, readyMs }] of Object.entries(times)) console.log(`  ${name}: Lisp ready ${readyMs}, drawn ${treeMs}`);
  } catch (error) {
    console.log(`  the page: ${JSON.stringify(await (tabNow?.evaluate("[document.querySelector('input[data-form]')?.value, document.activeElement?.outerHTML.slice(0, 200), document.querySelector('.ui-body')?.innerText.slice(-700)]")))}`);
    throw error;
  } finally {
    await quit();
    if (running) await server.stop();
    await until('the browser to leave its profile', () => {
      try { fs.rmSync(profile, { recursive: true, force: true }); return true; } catch { return false; }
    });
  }
  console.log(failures() ? `${failures()} FAILED` : 'all passed');
  process.exit(failures() ? 1 : 0);
})().catch((error) => { console.error('FAILED', error); process.exit(1); });
