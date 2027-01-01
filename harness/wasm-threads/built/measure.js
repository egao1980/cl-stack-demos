// Run the page of the built VM in a headless browser.
//   node --experimental-websocket measure.js SITE_DIR OUT_DIR [BROWSER_EXE] [MINUTES]
// From a plain server, then from one that isolates the page; then our suites, and
// mixed work for MINUTES (0: not at all). Writes OUT_DIR/built-measurements.json.
const fs = require('fs');
const path = require('path');
const { start: serve } = require('../two/serve.js');
const { withBrowser } = require('../browser.js');

const [site, out] = process.argv.slice(2, 4).map((name) => path.resolve(name));
const minutes = Number(process.argv[5] ?? 10);

const measure = async ({ version, open, evaluate }) => {
  const results = { browser: version };
  const report = (label, result) => { results[label] = result; console.log(`-- ${label}\n${JSON.stringify(result, null, 2)}`); };
  const plain = await serve(site, 0, false);
  const isolating = await serve(site, 0, true);
  const url = (server, query = '') => `http://127.0.0.1:${server.address().port}/${query}`;
  try {
    await open(url(plain));
    report('plain server', await evaluate('window.results'));
    await open(url(isolating));
    report('server that isolates the page', await evaluate('window.results'));
    await open(url(isolating, '?wait'), false);
    report('our suites, 16 threads ready', await evaluate('runSuites(16)'));
    if (minutes) report('mixed work in four threads', await evaluate(`longRun(${minutes})`));
  } finally {
    plain.close();
    isolating.close();
  }
  return results;
};

// In a browser of its own each, since a page's compiled code outlives it.
const slowStart = (warm) => withBrowser(process.argv[4], async ({ open, evaluate }) => {
  const server = await serve(site, 0, true);
  try {
    await open(`http://127.0.0.1:${server.address().port}/?wait`, false);
    return await evaluate(`slowStart(${warm})`);
  } finally {
    server.close();
  }
});

(async () => {
  const results = await withBrowser(process.argv[4], measure);
  results['rounds in 15 s'] = { 'threads started at once': await slowStart(false), 'after a short call': await slowStart(true) };
  console.log(`-- rounds in 15 s\n${JSON.stringify(results['rounds in 15 s'], null, 2)}`);
  fs.writeFileSync(path.join(out, 'built-measurements.json'), JSON.stringify(results, null, 2) + '\n');
})().then(() => process.exit(0), (error) => { console.error('FAILED', error); process.exit(1); });
