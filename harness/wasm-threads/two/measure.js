// Run the two-image page in a headless browser and collect what it measured.
//   node --experimental-websocket measure.js SITE_DIR OUT_DIR [BROWSER_EXE]
// The VM without threads from a plain static server (what GitHub Pages is), and the
// VM with threads from a server that isolates the page. Writes OUT_DIR/measurements.json
// and a transcript on stdout.
const fs = require('fs');
const path = require('path');
const { start: serve } = require('./serve.js');
const { withBrowser } = require('../browser.js');

const [site, out] = process.argv.slice(2, 4).map((name) => path.resolve(name));

withBrowser(process.argv[4], async ({ version, open, evaluate }) => {
  const results = { browser: version, runs: [] };
  for (const [label, isolate, vm] of [
    ['VM without threads, plain static server', false, 'miser-worker.js'],
    ['VM with threads, server sends COOP and COEP', true, 'miser-worker-threads.js'],
  ]) {
    const server = await serve(site, 0, isolate);
    await open(`http://127.0.0.1:${server.address().port}/?vm=${vm}`);
    const result = await evaluate('window.results');
    server.close();
    results.runs.push({ label, headers: isolate ? 'COOP same-origin, COEP require-corp' : 'none', result });
    console.log(`-- ${label}\n${JSON.stringify(result, null, 2)}`);
  }
  fs.writeFileSync(path.join(out, 'measurements.json'), JSON.stringify(results, null, 2) + '\n');
}).then(() => process.exit(0), (error) => { console.error('FAILED', error); process.exit(1); });
