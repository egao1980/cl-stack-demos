// Check what a visitor with an old build gets when a new one is published at its address.
//   node --experimental-websocket check-update.js OLD_ROOT NEW_ROOT PATH
// Both roots are directories with the static copy (static-host.js) below PATH, such as
// wasm-pwa/. They are served one after the other at the same address.
'use strict';
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { EDGE, sleep, check, until, launch, openTab, failures } = require('./drive.js');
const { BASE, serve } = require('./pages-host.js');

const [oldRoot, newRoot, app] = process.argv.slice(2);

// What the build in ROOT calls its cache, and when its board was issued.
function build(root) {
  const read = (name) => fs.readFileSync(path.join(root, app, name), 'utf8');
  return { cache: `web-worker-pwa-${/PREFIX}(\w+)`/.exec(read('sw.js'))[1]}`, issued: JSON.parse(read('api/departures.json')).issued };
}

(async () => {
  const [before, after] = [build(oldRoot), build(newRoot)];
  console.log(`from ${before.cache}, board of ${before.issued}\nto   ${after.cache}, board of ${after.issued}`);
  check('two builds, two boards', [before.cache !== after.cache, before.issued !== after.issued], [true, true]);
  const profile = fs.mkdtempSync(path.join(os.tmpdir(), 'web-worker-pwa-update-'));
  let server = await serve(path.resolve(oldRoot));
  const url = `${server.origin}${BASE}${app}`;
  let { cdp, quit } = await launch(EDGE, profile);
  const board = (tab) => tab.evaluate("document.querySelector('#app .ui-text').textContent");
  const caches = (tab) => tab.evaluate("caches.keys().then((names) => names.sort())");
  const STORED = 'This is the copy stored in this browser.';
  try {
    console.log(`1. the old build, ${cdp.version}, a new profile`);
    let tab = await openTab(cdp, url);
    await tab.evaluate('navigator.serviceWorker.ready.then(() => true)');
    check('its board', (await board(tab)).includes(before.issued), true);
    await tab.reload();
    check('starts from its cache, with the stored board', [(await tab.results()).fromCache, await tab.origin(), await caches(tab)], [true, STORED, [before.cache]]);
    check('no word of a new version', await tab.id('update'), null);

    console.log('2. the new build at the same address');
    await server.stop();
    server = await serve(path.resolve(newRoot), server.port);
    await tab.reload();
    await tab.settled('the new version', "!document.getElementById('update').hidden");
    check('the page says so', await tab.id('update'), 'A new version is ready. It starts when all tabs and windows of this application have been closed.');
    check('both are kept', await caches(tab), [before.cache, after.cache].sort());
    const waiting = () => tab.evaluate('navigator.serviceWorker.getRegistration().then((r) => [!!r.active, !!r.waiting])');
    check('the old one runs, the new one waits', await waiting(), [true, true]);
    await tab.reload();
    check('also after a reload', [await waiting(), (await board(tab)).includes(before.issued)], [[true, true], true]);

    console.log('3. all its tabs are closed, and it is opened again');
    const blank = await cdp.send('Target.createTarget', { url: 'about:blank' });
    await tab.close();
    await sleep(1000);
    const sent = server.log.length;
    tab = await openTab(cdp, url);
    await cdp.send('Target.closeTarget', blank);
    check('the new one, from its cache', [(await tab.results()).fromCache, await caches(tab), await waiting(), await tab.id('update')], [true, [after.cache], [true, false], null]);
    check('the stored board is still there', [(await board(tab)).includes(before.issued), await tab.rows(), await tab.origin()], [true, 5, STORED]);
    check('octets cross the bridge, says Lisp', (await tab.results()).octets, 'native');
    check('files sent by the server', server.log.slice(sent).filter((r) => r.status === 200).map((r) => r.name), []);
    await tab.refresh();
    check('Refresh: the new board', [(await board(tab)).includes(after.issued), await tab.failure()], [true, null]);

    console.log('4. the browser is closed, the server is stopped, the browser starts again');
    await quit();
    await server.stop();
    ({ cdp, quit } = await launch(EDGE, profile));
    tab = await openTab(cdp, url);
    check('the new one, with the stored board', [(await tab.results()).octets, (await board(tab)).includes(after.issued), await tab.origin()], ['native', true, STORED]);
    await tab.refresh();
    check('Refresh: the condition', [(await tab.failure())?.split(':')[0], await tab.rows()], ['HTTP-CONNECTION-ERROR', 5]);
  } finally {
    await quit();
    await server.stop();
    await until('the browser to leave its profile', () => {
      try { fs.rmSync(profile, { recursive: true, force: true }); return true; } catch { return false; }
    });
  }
  console.log(failures() ? `${failures()} FAILED` : 'all passed');
  process.exit(failures() ? 1 : 0);
})().catch((error) => { console.error('FAILED', error); process.exit(1); });