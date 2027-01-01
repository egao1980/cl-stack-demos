// Use the two packaged builds in a headless browser as a person would: a first visit, a
// reload, a start with the server stopped, a new build at the same address. Check what the
// page shows, measure the starts, take the frames of the video.
//   node web/check.js OLD_PACKAGE NEW_PACKAGE OUT_DIR
// The browser is $BROWSER, with a new profile. The server answers as GitHub Pages does: below
// /site/, with ten minutes in the browser's cache. Exit 1 when a check fails.
'use strict';
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { EDGE, sleep, check, until, launch, openTab, failures } = require('../../web-worker-pwa/web/drive.js');
const { BASE, serve } = require('../../web-worker-pwa/web/pages-host.js');

const [oldSite, newSite, out] = process.argv.slice(2, 5).map((name) => path.resolve(name));
const frames = path.join(out, 'frames');
const RUNS = 9;
const STORED = 'This is the copy stored in this browser.';
const median = (all) => [...all].sort((a, b) => a - b)[all.length >> 1];
const digest = (site) => JSON.parse(/^const BUILD = (.*);$/m.exec(fs.readFileSync(path.join(site, 'sw.js'), 'utf8'))[1]).digest;
let frame = 0;

// COUNT frames with a caption that is not part of the page.
async function shoot(tab, count, caption) {
  await tab.evaluate(`(() => {
    let bar = document.getElementById('caption');
    if (!bar) {
      bar = document.createElement('div');
      bar.id = 'caption';
      bar.style = 'position:fixed;left:0;right:0;bottom:0;padding:.6rem 1rem;background:#1b1f24;color:#fff;text-align:center';
      document.body.append(bar);
    }
    bar.textContent = ${JSON.stringify(caption)};
  })()`);
  const { data } = await tab.send('Page.captureScreenshot', { format: 'png' });
  for (let i = 0; i < count; i++) fs.writeFileSync(path.join(frames, `f${String(frame++).padStart(4, '0')}.png`), Buffer.from(data, 'base64'));
}

const notice = (tab) => tab.evaluate("document.querySelector('.pwa-update')?.textContent ?? null");
const caches = (tab) => tab.evaluate('caches.keys().then((names) => names.length)');
const title = (tab) => tab.evaluate("getComputedStyle(document.querySelector('.ui-title')).backgroundColor");
const BLUE = 'rgb(31, 58, 95)';
const GREEN = 'rgb(20, 83, 45)';
async function starts(tab) {
  const all = [];
  for (let i = 0; i < RUNS; i++) { await tab.reload(); await tab.settled('the start', 'window.results.readyMs !== null'); all.push(await tab.results()); }
  return Object.fromEntries(['readyMs', 'boardMs'].map((key) => [key, Math.round(median(all.map((r) => r[key])))]));
}

(async () => {
  fs.rmSync(frames, { recursive: true, force: true });
  fs.mkdirSync(frames, { recursive: true });
  check('two builds', digest(oldSite) !== digest(newSite), true);
  const profile = fs.mkdtempSync(path.join(os.tmpdir(), 'pwa-packaging-'));
  const times = {};
  let server = await serve(oldSite);
  const url = `${server.origin}${BASE}`;
  let { cdp, quit } = await launch(process.env.BROWSER || EDGE, profile);
  try {
    console.log(`1. the first visit, ${cdp.version}, a new profile`);
    let tab = await openTab(cdp, url);
    await tab.settled('the start', 'window.results.readyMs !== null');
    const first = await tab.results();
    times['first visit'] = { readyMs: Math.round(first.readyMs), boardMs: Math.round(first.boardMs) };
    check('the board', [await tab.edition(), await tab.rows(), await tab.origin()], ['Edition 1', 5, 'Fetched from the server and stored in this browser.']);
    await shoot(tab, 16, 'The packaged application, the first visit');
    await tab.evaluate('navigator.serviceWorker.ready.then(() => true)');
    check('requests that failed', server.log.filter((r) => r.status >= 400).map((r) => r.name), []);
    const sent = server.log.filter((r) => r.status === 200);
    console.log(`  sent: ${new Set(sent.map((r) => r.name)).size} files, ${sent.reduce((sum, r) => sum + r.bytes, 0)} bytes`);
    const { installabilityErrors } = await tab.send('Page.getInstallabilityErrors');
    check('what the browser has against installing it', installabilityErrors.map((e) => e.errorId), []);
    const manifest = await tab.send('Page.getAppManifest');
    check('errors in the manifest', manifest.errors, []);

    console.log('2. a reload');
    const before = server.log.length;
    await tab.reload();
    await sleep(500);
    check('from the cache, with the stored board', [(await tab.results()).fromCache, await tab.edition(), await tab.origin()], [true, 'Edition 1', STORED]);
    check('files sent by the server', server.log.slice(before).filter((r) => r.status === 200).map((r) => r.name), []);
    times['from the cache'] = await starts(tab);

    console.log('3. the browser is closed, the server is stopped, the browser starts again');
    await quit();
    await server.stop();
    ({ cdp, quit } = await launch(process.env.BROWSER || EDGE, profile));
    tab = await openTab(cdp, url);
    check('the board', [await tab.edition(), await tab.rows(), await tab.origin()], ['Edition 1', 5, STORED]);
    await shoot(tab, 18, 'The server is stopped, the browser was closed and started again');
    await tab.refresh();
    check('Refresh: the condition, and the board is still there', [(await tab.failure())?.split(':')[0], await tab.rows()], ['HTTP-CONNECTION-ERROR', 5]);
    await shoot(tab, 16, 'Refresh with the server stopped');
    times['server stopped'] = await starts(tab);

    console.log('4. the next build at the same address');
    server = await serve(newSite, server.port);
    await tab.reload();
    await tab.settled('the word of a new build', "!!document.querySelector('.pwa-update')");
    console.log(`  the page says: ${await notice(tab)}`);
    check('the old one runs, both are kept', [await title(tab), await caches(tab)], [BLUE, 2]);
    await shoot(tab, 20, 'A new build is on the server: this one runs on');
    await tab.reload();
    check('also after a reload', await title(tab), BLUE);

    console.log('5. its last tab is closed, and it is opened again');
    const { targetId } = await cdp.send('Target.createTarget', { url: 'about:blank' });
    await tab.close();
    await sleep(1000);
    const sofar = server.log.length;
    tab = await openTab(cdp, url);
    await cdp.send('Target.closeTarget', { targetId });
    await tab.settled('the old cache to go', 'caches.keys().then((names) => names.length === 1)');
    check('the new build, from its cache', [(await tab.results()).fromCache, await title(tab), await notice(tab)], [true, GREEN, null]);
    check('the stored board is still there', [await tab.edition(), await tab.origin()], ['Edition 1', STORED]);
    check('files sent by the server', server.log.slice(sofar).filter((r) => r.status === 200).map((r) => r.name), []);
    await shoot(tab, 14, 'All its tabs were closed: the new build starts');
    await tab.refresh();
    check('Refresh: the new board', [await tab.edition(), await tab.failure()], ['Edition 2', null]);
    await shoot(tab, 16, 'Refresh');
    console.log(`start times, ms from the navigation (median of ${RUNS}, but one first visit)`);
    for (const [name, { boardMs, readyMs }] of Object.entries(times)) console.log(`  ${name}: board ${boardMs}, ready ${readyMs}`);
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
