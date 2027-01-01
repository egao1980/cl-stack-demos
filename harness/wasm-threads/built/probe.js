// Load a Lisp source file in the VM with threads, under Node.
//   node probe.js MISER_WORKER_THREADS_JS WORK_WORLD FILE
const fs = require('fs');
const path = require('path');

(async () => {
  const [script, world, file] = process.argv.slice(2);
  const miser = await require(path.resolve(script))({ print: console.log, printErr: console.error });
  miser.boot(fs.readFileSync(world));
  miser.FS.writeFile('/probe.lisp', fs.readFileSync(file));
  miser.call('work:run-file', '/probe.lisp');
  process.exit(0);
})().catch((error) => { console.error('FAILED', error.message); process.exit(1); });
