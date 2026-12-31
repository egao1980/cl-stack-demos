// The Lisp side of the page: a web worker that holds the Miser VM (WebAssembly)
// and one loaded world. Each message is one call: {id, form} in,
// {id, value, ms, ...} out. The world is loaded on the first message and kept.
// The first message names the world file ({world}). It is not read from the worker's
// URL: a script answered by a service worker has the URL of the cached response,
// without the query.
importScripts('miser.js');

let lisp = null; // promise of the booted module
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
  }).then(async (M) => {
    timings.runtimeMs = performance.now() - t0;
    const bytes = new Uint8Array(await world);
    timings.fetchMs = performance.now() - t0;
    M.FS.writeFile('/app.mir', bytes);
    const status = M.ccall('miser_boot', 'number', ['string'], ['/app.mir']);
    if (status !== 0) throw new Error('miser_boot returned ' + status);
    M.FS.unlink('/app.mir'); // the VM has its own copy now
    timings.bootMs = performance.now() - t0;
    timings.worldBytes = bytes.length;
    return M;
  });
}

onmessage = async (event) => {
  const { id, form, world } = event.data;
  try {
    const first = lisp === null;
    if (first) lisp = boot(world || 'app.mir');
    const M = await lisp;
    const t0 = performance.now();
    M.FS.writeFile('/req', form);
    M.ccall('miser_run', 'number', [], []);
    const value = M.FS.readFile('/resp', { encoding: 'utf8' });
    postMessage({
      id,
      value,
      ms: performance.now() - t0,
      memoryMiB: M.HEAPU8.length / 1048576,
      boot: first ? timings : undefined,
    });
  } catch (error) {
    postMessage({ id, error: String(error) });
  }
};
