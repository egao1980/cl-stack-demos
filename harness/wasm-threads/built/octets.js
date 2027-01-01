// Octets over miser.HEAPU8 from four threads, under Node (octets.lisp).
//   node octets.js MISER_WORKER_THREADS_JS WORLD
const fs = require('fs');
const path = require('path');

(async () => {
  let miser = null;
  let grown = 0;
  let memory = 0;
  miser = await require(path.resolve(process.argv[2]))({ threads: 4, hostFunctions: {
    'add-one'(text) {
      const [start, count] = text.split(' ').map(Number);
      const view = miser.HEAPU8; // the whole memory now: another thread can have grown it
      if (view.length !== memory) { memory = view.length; grown++; }
      for (let i = start; i < start + count; i++) view[i]++;
      return '';
    },
  } });
  miser.boot(fs.readFileSync(process.argv[3]));
  const start = performance.now();
  console.log(`${miser.call('octets:run', '100')} vectors passed from four threads, each changed in place and checked, `
    + `in ${Math.round(performance.now() - start)} ms; the memory had ${grown} sizes meanwhile`);
  process.exit(0);
})().catch((error) => { console.error('FAILED', error.message); process.exit(1); });
