// Run the suites of our concurrency libraries on the VM with threads, under Node.
//   node suites.js MISER_WORKER_THREADS_JS SUITES_WORLD [THREADS] [SYSTEM...]
const fs = require('fs');
const path = require('path');

const [script, world, threads = '8', ...names] = process.argv.slice(2);
const SUITES = ['concurrency-protocol/conformance', 'concurrency-protocol/tests',
  'cl-stack-executors/tests', 'cl-stack-executors/promises/tests'];

(async () => {
  const createMiser = require(path.resolve(script));
  let failures = 0;
  for (const suite of names.length ? names : SUITES) {
    const lines = [];
    const keep = (line) => lines.push(line.replace(/\x1b\[\d*m/g, ''));
    const miser = await createMiser({ print: keep, printErr: keep, threads: Number(threads) });
    miser.boot(fs.readFileSync(world));
    if (suite === (names[0] ?? SUITES[0])) console.log(miser.call('suites:backend'));
    const start = performance.now();
    let answer;
    try { answer = miser.call('suites:run', suite); } catch (error) { answer = `ended: ${error.message}`; }
    const seconds = ((performance.now() - start) / 1000).toFixed(1);
    const summary = lines.filter((line) => /tests? (completed|passed|failed)/.test(line)).map((line) => line.trim()).join(' ');
    console.log(`${suite}: ${answer} in ${seconds} s. ${summary}`);
    if (answer !== 'passed') {
      failures++;
      console.log(lines.filter((line) => /×|✗|^\s*\d+\) |Error|error/.test(line)).slice(0, 60).join('\n'));
      fs.writeFileSync(`${world}.${suite.replaceAll('/', '-')}.log`, lines.join('\n'));
    }
  }
  process.exit(failures ? 1 : 0);
})();
