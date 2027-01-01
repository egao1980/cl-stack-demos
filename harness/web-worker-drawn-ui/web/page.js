// The page: starts the worker, hands it the canvas, and lets renderedUi carry what the person
// does. It knows no widget. window.results is for the tests.
'use strict';

const $ = (id) => document.getElementById(id);
const results = { bootMs: null, firstFrameMs: null, frames: 0, ended: null, errors: [], latencies: [] };
window.results = results;

if (location.protocol === 'file:') {
  $('notice').hidden = false;
  $('notice').textContent = 'The page was opened as a file. It has to come over HTTP: node web/serve.js work/out/site 8497';
  throw new Error('opened as a file');
}

const worker = new Worker('worker.js');
const waiting = new Map(); // id -> { resolve, reject }
let next = 0;
let host = null; // what renderedUi.attach gave
let asked = null; // when the oldest input that no frame shows yet was sent

function call(op, args = null) {
  return new Promise((resolve, reject) => {
    const id = ++next;
    waiting.set(id, { resolve, reject });
    worker.postMessage({ call: JSON.stringify({ kind: 'call', id, op, args }) });
  });
}
window.callLisp = call;

worker.onmessage = ({ data }) => {
  if (data.ready) { results.bootMs = data.ready.bootMs; return; }
  if (data.memoryMiB) { results.memoryMiB = data.memoryMiB; return; }
  if (data.failed) { results.errors.push(data.failed); $('status').textContent = data.failed; return; }
  if (data.note) { host?.note(data.note); return; }
  const { id, ok, value, error } = JSON.parse(data.answer);
  const { resolve, reject } = waiting.get(id);
  waiting.delete(id);
  if (ok) resolve(value); else reject(new Error(`${error.name}: ${error.message}`));
};

function attach() {
  host?.detach();
  asked = null;
  host = renderedUi.attach({
    stage: $('stage'), canvas: $('main'), name: 'main',
    call(operation, args) {
      if (operation === 'ui.input') asked ??= performance.now();
      return call(operation, args);
    },
    onFrame(number) {
      const now = performance.now();
      results.firstFrameMs ??= now;
      results.frames = number;
      if (asked !== null) { results.latencies.push(now - asked); asked = null; }
      const last = results.latencies.at(-1);
      $('status').textContent = `${number} frames${last ? `, the last ${last.toFixed(0)} ms after the input` : ''}`;
    },
    onEnded(error) { results.ended = { error }; $('status').textContent = error ? `The program broke: ${error}` : 'The program has ended'; },
    onError(error) { results.errors.push(String(error)); },
  });
}

async function show(program) {
  await call('end'); // the old program says goodbye to the host that showed it
  results.ended = null;
  results.frames = 0;
  attach();
  await call('run', { program });
}
window.showProgram = async (program) => { $('program').value = program; await show(program); };

const canvas = $('main').transferControlToOffscreen();
worker.postMessage({ start: { config: {}, canvas } }, [canvas]);
call('programs').then(async (names) => {
  $('program').append(...names.map((name) => new Option(name, name)));
  $('program').value = new URLSearchParams(location.search).get('program') ?? 'vocabulary';
  $('program').addEventListener('change', () => { show($('program').value); });
  await show($('program').value);
}).catch((error) => { results.errors.push(String(error)); });
