// window.startImage(vm, options) starts an image; window.results is what the page found.
const out = document.getElementById('out');
document.getElementById('isolated').textContent = self.crossOriginIsolated ? 'cross-origin isolated' : 'not isolated';

async function startImage(vm, { threads = 8, world = 'work.mir', name = 'the worker of the VM' } = {}) {
  const worker = new Worker('worker.js', { name });
  const pending = new Map();
  let next = 1;
  worker.onmessage = ({ data }) => { pending.get(data.id)(data); pending.delete(data.id); };
  worker.onerror = (event) => { for (const resolve of pending.values()) resolve({ error: event.message || 'worker error' }); pending.clear(); };
  const send = async (op, rest = {}) => {
    const answer = await new Promise((resolve) => { pending.set(next, resolve); worker.postMessage({ id: next++, op, ...rest }); });
    if (answer.error !== undefined) throw new Error(answer.error);
    return answer;
  };
  const t0 = performance.now();
  const started = await send('start', { vm, world, threads });
  return { send, call: async (name, argument = '') => send('call', { name, argument }),
    startMs: performance.now() - t0, inWorker: started, end: () => worker.terminate() };
}

const median = (list) => [...list].sort((a, b) => a - b)[Math.floor(list.length / 2)];
const round = (n) => +n.toFixed(1);
// Run the JOBS, functions that return calls, in turn five times: the median time of each.
async function medians(jobs) {
  const times = {};
  for (const label in jobs) await jobs[label](); // warm
  for (let i = 0; i < 5; i++) for (const label in jobs) (times[label] ??= []).push((await jobs[label]()).ms);
  return Object.fromEntries(Object.entries(times).map(([label, list]) => [label, round(median(list))]));
}

async function runAll() {
  const r = { crossOriginIsolated: self.crossOriginIsolated };
  let image;
  try {
    image = await startImage('miser-worker-threads.js');
  } catch (error) {
    r.withThreads = { error: error.message };
  }
  if (image) {
    r.withThreads = {
      threadsAtOnce: (await image.call('work:limit', '20')).value,
      threadsInTurnInOneCall: (await image.call('work:in-turn', '100')).value,
      unhandledErrorInAThread: (await image.call('work:problems')).value,
      reported: (await image.send('lines')).lines.slice(0, 1),
      hostCallInAThread: (await image.call('work:host-in-thread', 'where')).value,
      sharedMemory: await image.send('views'),
    };
    image.end();
  }
  // Start and memory, each image alone, the median of five.
  const costs = async (vm, threads) => {
    const starts = [], memory = [];
    for (let i = 0; i < 6; i++) {
      const one = await startImage(vm, { threads });
      if (i) starts.push(one.startMs); // the first compiles
      memory.push((await one.send('memory')).bytes);
      one.end();
    }
    return { startMs: round(median(starts)), memoryMiB: round(median(memory) / 1048576) };
  };
  const plain = await startImage('miser-worker.js');
  r.withoutThreads = await costs('miser-worker.js');
  const jobs = { spin: 48_000_000, allocate: 960_000 };
  if (image) {
    r.withThreads.costs = {};
    for (const threads of [0, 4, 8, 16]) r.withThreads.costs[`${threads} threads ready`] = await costs('miser-worker-threads.js', threads);
    const one = await startImage('miser-worker-threads.js');
    r.sameWorkMs = {};
    for (const [job, size] of Object.entries(jobs)) {
      const variants = { 'VM without threads': () => plain.call(`work:${job}`, `${size}`), 'VM with threads, none made': () => one.call(`work:${job}`, `${size}`) };
      for (const threads of [1, 2, 4, 8]) variants[`shared by ${threads}`] = () => one.call(`work:${job}-in-threads`, `${threads} ${size}`);
      r.sameWorkMs[job] = await medians(variants);
    }
    one.end();
  }
  plain.end();
  r.hardwareConcurrency = navigator.hardwareConcurrency;
  return r;
}

// Our libraries' suites, for measure.js. One case has twelve threads at once.
async function runSuites(threads) {
  const answers = {};
  for (const suite of ['concurrency-protocol/conformance', 'concurrency-protocol/tests', 'cl-stack-executors/tests', 'cl-stack-executors/promises/tests']) {
    const image = await startImage('miser-worker-threads.js', { world: 'suites.mir', threads });
    const answer = await image.call('suites:run', suite).catch((error) => ({ value: error.message, ms: 0 }));
    const { lines } = await image.send('lines').catch(() => ({ lines: [] }));
    answers[suite] = { answer: answer.value, seconds: round(answer.ms / 1000),
      tests: lines.filter((line) => /tests? (completed|passed|failed)/.test(line)).map((line) => line.trim()).join(' ') };
    if (answer.value !== 'passed') answers[suite].log = lines.slice(-60);
    image.end();
  }
  return answers;
}

// Fifteen seconds of the mixed work, in threads that start as soon as the image is ready,
// or after a short call and a wait. The two are the same: a running thread moves on to
// V8's optimized code by itself. Before miser#94 was fixed the first did a seventh.
async function slowStart(warm) {
  const image = await startImage('miser-worker-threads.js');
  if (warm) {
    await image.call('work:spin', '3000000');
    await new Promise((resolve) => setTimeout(resolve, 1500));
  }
  await image.call('work:start', '4');
  await new Promise((resolve) => setTimeout(resolve, 15_000));
  const { value } = await image.call('work:stop');
  image.end();
  return value;
}

// Mixed work in four threads for so many minutes, looked at every ten seconds.
async function longRun(minutes) {
  const image = await startImage('miser-worker-threads.js');
  const samples = [];
  await image.call('work:start', '4');
  const t0 = performance.now();
  while (performance.now() - t0 < minutes * 60_000) {
    await new Promise((resolve) => setTimeout(resolve, 10_000));
    const { value, ms } = await image.call('work:status');
    samples.push({ s: Math.round((performance.now() - t0) / 1000), rounds: value, callMs: round(ms),
      memoryMiB: round((await image.send('memory')).bytes / 1048576) });
    out.textContent = JSON.stringify(samples.at(-1));
  }
  const stopped = await image.call('work:stop');
  image.end();
  return { minutes, samples: samples.filter((_, i) => i % 6 === 5 || i < 3), last: stopped.value,
    slowestCallMs: Math.max(...samples.map((sample) => sample.callMs)),
    mostMemoryMiB: Math.max(...samples.map((sample) => sample.memoryMiB)) };
}

if (!new URLSearchParams(location.search).has('wait')) {
  runAll().catch((error) => ({ failed: String(error.stack ?? error) }))
    .then((r) => { window.results = r; out.textContent = JSON.stringify(r, null, 2); document.title = 'done'; });
}
