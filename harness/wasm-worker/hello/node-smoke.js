// Smoke test under Node of the files the browser worker loads: for each world
// in the site, boot it from the in-memory file system and answer a few calls.
//   node node-smoke.js SITE_DIR [REQUEST...]   (requests replace the defaults)
const fs = require('fs');
const path = require('path');
const site = process.argv[2];
const custom = process.argv.slice(3);
const createMiser = require(path.join(site, 'miser.js'));

const REQUESTS = {
  eval: ['(hello "node")', '(reduce #\'+ (loop for i below 100000 collect i))', '(car 1)', '(hello "node again")'],
  json: ['{"op": "hello", "name": "node"}', '{"op": "sum", "numbers": [1, 2.5, 1e3]}',
         '{"op": "echo", "value": {"nested": [true, null, "π"]}}', '{"op": "nope"}', '{"op": '],
};

async function run(world) {
  const t0 = performance.now();
  const M = await createMiser({ print: (s) => console.log('  [lisp out]', s), printErr: (s) => console.log('  [lisp err]', s) });
  M.FS.writeFile('/app.mir', fs.readFileSync(path.join(site, world)));
  const boot = M.ccall('miser_boot', 'number', ['string'], ['/app.mir']);
  console.log(`${world}: boot status ${boot} in ${(performance.now() - t0).toFixed(1)} ms`);
  if (boot !== 0) throw new Error('boot failed');
  for (const request of custom.length ? custom : REQUESTS[world.includes('json') ? 'json' : 'eval']) {
    const a = performance.now();
    M.FS.writeFile('/req', request);
    M.ccall('miser_run', 'number', [], []);
    const response = M.FS.readFile('/resp', { encoding: 'utf8' });
    console.log(`  ${(performance.now() - a).toFixed(2).padStart(8)} ms  ${request}\n            => ${response}`);
  }
  console.log(`  wasm memory ${(M.HEAPU8.length / 1048576).toFixed(1)} MiB`);
}

(async () => {
  for (const world of fs.readdirSync(site).filter((name) => name.endsWith('.mir')).sort()) await run(world);
})().catch((e) => { console.error('FAILED', e); process.exit(1); });
