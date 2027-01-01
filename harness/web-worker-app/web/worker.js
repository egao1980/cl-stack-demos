// The Lisp side of the page: a web worker with Miser's VM and the application's world.
//
// The page's first message is { config, title }. Every other is the text of a message for
// Lisp, and is answered with { answer, ms, memoryMiB }, or later with
// { answer, late, memoryMiB } when its operation waits. What comes besides:
// { ready } once, { log } for a log record, { title } when Lisp sets the page's title,
// { failed } when the image did not start.
importScripts('miser-worker.js', 'js/modules.js'); // modules.js loads the files of (js-modules)

// What this application calls besides the facade's functions. A worker cannot reach the
// document: it keeps the title and tells the page to change it.
let title = '';
jsBridge.register('page.title', () => title);
jsBridge.register('page.setTitle', (text) => {
  title = text;
  postMessage({ title });
  return null;
});

// A function that answers later: the operation "price" waits for it.
const PRICES = { tea: '3.50', coffee: '4.20' };
jsBridge.register('shop.price', async (item) => {
  await new Promise((resolve) => setTimeout(resolve, 600));
  if (!(item in PRICES)) throw new RangeError(`no price for ${item}`);
  return PRICES[item];
});

async function bytes(name) {
  const response = await fetch(name);
  if (!response.ok) throw new Error(`${name}: HTTP ${response.status}`);
  return new Uint8Array(await response.arrayBuffer());
}

async function start({ config, title: pageTitle }) {
  const began = performance.now();
  webWorkerHost.config = config;
  title = pageTitle;
  const [miser, world, settings] = await Promise.all([
    createMiser({ print: (line) => console.log(line), printErr: (line) => console.error(line),
                  hostFunctions: jsBridge.hostFunctions })
      .then((vm) => jsBridge.attach(vm)), // octets go straight to and from the VM's memory
    bytes('app.mir'),
    bytes('app.toml'),
  ]);
  const loaded = performance.now();
  // The answers of operations that waited; without this they go out as { answer } alone.
  webWorkerHost.postAnswer = (answer) => postMessage({ answer, late: true, memoryMiB: memoryMiB(miser) });
  miser.FS.writeFile('/app.toml', settings);
  miser.boot(world);
  const booted = performance.now();
  const octets = miser.call('web-worker-app:start', '/app.toml'); // native, or base64 without attach
  jsBridge.connect((text) => miser.call('web-worker-app:entry', text));
  postMessage({ ready: { loadMs: loaded - began, bootMs: booted - loaded, startMs: performance.now() - booted, octets } });
  return miser;
}

const memoryMiB = (miser) => miser.HEAPU8.length / 1048576;
let lisp = null; // promise of the VM

onmessage = async ({ data }) => {
  try {
    if (lisp === null) {
      lisp = start(data);
      await lisp;
      return;
    }
    const miser = await lisp;
    const began = performance.now();
    const answer = miser.call('web-worker-app:entry', data);
    if (answer === '') return; // the operation waits: postAnswer gets its answer
    postMessage({ answer, ms: performance.now() - began, memoryMiB: memoryMiB(miser) });
  } catch (error) {
    postMessage({ failed: String(error) });
  }
};
