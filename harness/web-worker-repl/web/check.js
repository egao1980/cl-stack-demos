// Use the packaged REPL in a headless browser as a person would: type, press Enter and the
// arrow keys, choose restarts, end an evaluation that does not end, start with the server
// stopped, save the image and start from it. Check what the page shows, measure, take the frames of the video.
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
    const imageText = () => q("document.querySelector('.ui-body > .ui-stack:last-child > .ui-text').textContent");
    const imageSays = (part) => until(`the page to say: ${part}`, async () => (await imageText()).includes(part));
    const save = async () => {
      await press('Save the image');
      await imageSays('A reload starts from the image saved');
      return q('window.results.saveMs');
    };
    // What the page ended up with after PRESSED, a button that starts another world.
    const another = async (pressed) => { await q('window.leaving = true'); await press(pressed); await started(); };
    // Change the files of the saved image from a page without the application: WORK gets the
    // files a and b.
    const tamper = async (work) => {
      await q('window.leaving = true');
      await tab.send('Page.navigate', { url: `${url}icons/icon-192.png` });
      await tab.settled('a page without Lisp', "location.pathname.endsWith('icons/icon-192.png') && document.readyState === 'complete'");
      await q(`(async () => {
        let directory = await navigator.storage.getDirectory();
        for (const part of ['saved-worlds', encodeURIComponent('${BASE}')]) directory = await directory.getDirectoryHandle(part);
        const files = [];
        for (const name of ['a', 'b']) {
          const handle = await directory.getFileHandle(name);
          const bytes = new Uint8Array(await (await handle.getFile()).arrayBuffer());
          files.push({ bytes, write: async (contents) => { const out = await handle.createWritable(); await out.write(contents); await out.close(); } });
        }
        const head = ({ bytes }) => JSON.parse(new TextDecoder().decode(bytes.subarray(0, 4096)).replace(/\\0+$/, ''));
        const withHead = (value, body) => { const all = new Uint8Array(4096 + body.length); all.set(new TextEncoder().encode(JSON.stringify(value))); all.set(body, 4096); return all; };
        const used = files.find(({ bytes }) => bytes.length > 0), free = files.find(({ bytes }) => bytes.length === 0);
        await (${work})({ used, free, head, withHead });
      })()`);
      return go('Page.navigate', { url });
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

    console.log('7. the saved image, with the server stopped');
    const keep = 'The image is saved in the browser: everything the world has';
    await go('Page.reload'); // the transcript is full
    check('at first', await imageText(), 'No image is saved. A reload starts a new world.');
    await enter('(defpackage :shop (:use :cl))', null);
    await enter('(in-package :shop)', null);
    check('a definition', (await enter('(defun price (item) (if (eq item :tea) 3 (error "No price for ~a." item)))', keep)).at(-1), '=> PRICE');
    await shoot(4, keep);
    const saveMs = [await save()];
    const savedText = await imageText();
    console.log(`  ${savedText}`);
    await shoot(12, keep);
    const back = 'After a reload it is all there, the transcript too';
    await go('Page.reload');
    check('its buttons are on the screen', await q("(() => { const b = [...document.querySelectorAll('.ui-body > .ui-stack:last-child .ui-button')].filter((e) => e.offsetParent).map((e) => e.getBoundingClientRect()), body = document.querySelector('.ui-body').getBoundingClientRect(); return [b.length, b.every((r) => r.bottom <= body.bottom && r.right <= body.right)]; })()"), [3, true]);
    check('after a reload the page says so', await imageText(), savedText.replace('A reload starts from', 'This world started from').replace(/$/, ' Save again to keep what you define from now on.'));
    check('the package and the definition', await enter('(price :tea)', back), ['SHOP> (price :tea)', '=> 3']);
    await shoot(14, back);
    const loopText = 'With a saved image, (loop) costs only what came after it';
    await enter('(defun later () 1)', null);
    await enter('(loop)', loopText, null);
    await tab.settled('the bar', "!document.getElementById('busy').hidden");
    console.log(`  (loop): ${await q("document.querySelector('#busy').innerText.replace(/\\s+/g, ' ')")}`);
    await shoot(10, loopText);
    const stopAt = Date.now();
    await another('Stop it');
    console.log(`  the saved world ${Date.now() - stopAt} ms after the button was pressed`);
    check('the entry of the stopped form', (await last())[1].startsWith('This evaluation was stopped together with its world. This one started from the image saved'), true);
    check('the definition is back', (await enter('(price :tea)', loopText)).at(-1), '=> 3');
    await shoot(14, loopText);
    check('what came after the image is not', (await enter('(later)', null, 'Stopped at level 1'))[1], 'UNDEFINED-FUNCTION, debugger level 1');
    check('no image while the debugger is open', await q("[[...document.querySelectorAll('button')].find((b) => b.textContent === 'Save the image').disabled, [...document.querySelectorAll('.ui-body > .ui-stack:last-child > .ui-text')].filter((t) => t.offsetParent).at(-1).textContent]"),
      [true, 'No image can be saved while the debugger is open: the form that waits there would be lost.']);
    check('asked past the button, it is refused too', await q('lisp.saveWorld().then(() => null, (error) => error.message)'), 'a form is being evaluated or waits in the debugger.');
    await press('ABORT');
    await settledAs('Ready.');
    for (let i = 0; i < 4; i++) saveMs.push(await save());
    times['from the saved image, server stopped'] = await starts();
    console.log(`  saved 5 times, median ${median(saveMs).toFixed(0)} ms from the button to the file; memory after a restore ${(await tab.results()).memoryMiB.toFixed(1)} MiB`);

    await another('Start a new world');
    check('a new world, the image is kept', (await imageText()).startsWith('This is a new world. The image saved'), true);
    check('without its definitions', (await enter('(price :tea)', null, 'Stopped at level 1'))[1], 'UNDEFINED-FUNCTION, debugger level 1');
    await another('Use the saved image');
    check('and back', (await enter('(price :tea)', null)).at(-1), '=> 3');

    console.log('8. images that cannot be used');
    const isNew = async () => (await enter('(package-name *package*)', null)).at(-1) === '=> "COMMON-LISP-USER"';
    const two = await openTab(cdp);
    await two.send('Page.navigate', { url });
    await two.settled('the second tab', 'window.results?.treeMs');
    check('another tab', await two.evaluate("[document.querySelector('.ui-body > .ui-stack:last-child > .ui-text').textContent, [...document.querySelectorAll('.ui-body > .ui-stack:last-child .ui-button')].filter((b) => b.offsetParent).length]"),
      ['Another tab has the saved image. This tab has a new world and cannot save it.', 0]);
    await two.close();
    await tab.send('Page.bringToFront');
    await tab.send('Storage.overrideQuotaForOrigin', { origin: server.origin, quotaSize: 1000000 });
    await press('Save the image');
    await until('the refusal', () => q("document.querySelector('.ui-body > .ui-stack:last-child > .ui-text:nth-child(2)').offsetParent !== null"));
    console.log(`  a full disk: ${await q("document.querySelector('.ui-body > .ui-stack:last-child > .ui-text:nth-child(2)').textContent")}`);
    await tab.send('Storage.overrideQuotaForOrigin', { origin: server.origin });
    await go('Page.reload');
    check('the old image is still good', (await enter('(price :tea)', null)).at(-1), '=> 3');

    await tamper('async ({ used, free }) => { const part = used.bytes.slice(0, 5000000); part.fill(0, 0, 4096); await free.write(part); }');
    check('a save that was cut off leaves the one before', (await enter('(price :tea)', null)).at(-1), '=> 3');
    await save();
    await tamper("async ({ used, head, withHead }) => used.write(withHead({ ...head(used), build: 'another' }, used.bytes.subarray(4096)))");
    console.log(`  another build: ${await imageText()}`);
    check('another build', [(await imageText()).includes('belongs to another version of this page'), await isNew()], [true, true]);
    await save();
    await tamper('async ({ used }) => { used.bytes.fill(7, 3000000, 3100000); await used.write(used.bytes); }');
    console.log(`  damaged: ${await imageText()}`);
    check('a damaged image', [(await imageText()).includes('could not be started'), await isNew()], [true, true]);
    await save();
    await tamper(`async ({ used, head, withHead }) => {
      const body = new Uint8Array(await new Response(new Blob(['no world']).stream().pipeThrough(new CompressionStream('gzip'))).arrayBuffer());
      await used.write(withHead({ ...head(used), bytes: body.length }, body));
    }`);
    console.log(`  no world: ${await imageText()}`);
    check('whole, but no world', [(await imageText()).includes('could not be started'), await isNew()], [true, true]);
    await press('Forget the saved image');
    await imageSays('No image is saved');
    await go('Page.reload');
    check('forgotten', [await imageText(), await isNew()], ['No image is saved. A reload starts a new world.', true]);
    // The files of the virtual machine are not in the image: it hangs where this one went on.
    await enter('(progn (with-open-file (out "/here" :direction :output) (print 1 out)) (push (lambda () (unless (probe-file "/here") (loop))) miser-sys:*init-hooks*) 1)', null);
    await save();
    await q('window.leaving = true');
    await tab.send('Page.reload');
    await tab.settled('the bar', "!window.leaving && !document.getElementById('busy').hidden");
    console.log(`  an image that hangs at its start: ${await q("document.querySelector('#busy').innerText.replace(/\\s+/g, ' ')")}`);
    await another('Start a new world');
    check('a way out of it', [(await imageText()).startsWith('This is a new world. The image saved'), await isNew()], [true, true]);
    await press('Forget the saved image');
    await imageSays('No image is saved');

    console.log('9. on a telephone');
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
