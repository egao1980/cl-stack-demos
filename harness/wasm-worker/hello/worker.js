// The Lisp side of the page: a web worker that holds the Miser VM (WebAssembly)
// and one loaded world. Each message is one call: {id, form} in,
// {id, value, ms, ...} out. The world is loaded on the first message and kept.
// The first message names the world file ({world}) and the page ({page}). They are
// not read from the worker's URL: a script answered by a service worker has the
// URL of the cached response, without the query.
importScripts('miser-worker.js');

let lisp = null; // promise of the booted module
let page = '';
const timings = {};

function boot(worldName) {
  const t0 = performance.now();
  const world = fetch(worldName).then((r) => {
    if (!r.ok) throw new Error(worldName + ': HTTP ' + r.status);
    return r.arrayBuffer();
  });
  return createMiser({
    print: (line) => postMessage({ log: line }),
    printErr: (line) => postMessage({ log: line }),
    // What Lisp can call, with MISER-SYS:HOST-CALL.
    hostFunctions: { 'page.url': () => page },
  }).then(async (miser) => {
    timings.runtimeMs = performance.now() - t0;
    const bytes = new Uint8Array(await world);
    timings.fetchMs = performance.now() - t0;
    miser.boot(bytes);
    timings.bootMs = performance.now() - t0;
    timings.worldBytes = bytes.length;
    return miser;
  });
}

onmessage = async (event) => {
  const { id, form, world } = event.data;
  const serve = world.includes('json') ? 'wasm-hello-json:serve' : 'wasm-hello:serve';
  try {
    const first = lisp === null;
    if (first) {
      page = event.data.page;
      lisp = boot(world);
    }
    const miser = await lisp;
    const t0 = performance.now();
    const value = miser.call(serve, form);
    postMessage({
      id,
      value,
      ms: performance.now() - t0,
      memoryMiB: miser.HEAPU8.length / 1048576,
      boot: first ? timings : undefined,
    });
  } catch (error) {
    postMessage({ id, error: String(error) });
  }
};
