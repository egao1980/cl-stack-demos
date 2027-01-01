// The Lisp side of the page: a web worker with Miser's VM and the world of the notes
// application.
//
// The page's first message is { config }. Every other is the text of a message for Lisp and
// is answered with { answer, ms }. What comes besides: { ready } once, { failed } when the
// image did not start.
importScripts('miser-worker.js', 'js/modules.js'); // modules.js loads the files of (js-modules)

async function bytes(name) {
  const response = await fetch(name);
  if (!response.ok) throw new Error(`${name}: HTTP ${response.status}`);
  return new Uint8Array(await response.arrayBuffer());
}

async function timed(times, name, work) {
  const began = performance.now();
  const value = await work;
  times[name] = performance.now() - began;
  return value;
}

async function start({ config }) {
  const times = {};
  webWorkerHost.config = config; // prepare reads storage.kind here
  const [miser, world, settings] = await Promise.all([
    createMiser({ print: (line) => console.log(line), printErr: (line) => console.error(line),
                  hostFunctions: jsBridge.hostFunctions })
      .then((vm) => jsBridge.attach(vm)), // octets go straight to and from the VM's memory
    bytes('app.mir'),
    bytes('app.toml'),
    timed(times, 'prepareMs', webWorkerStorage.prepare()),
  ]);
  webWorkerStorage.attach(miser.FS);
  miser.FS.writeFile('/app.toml', settings);
  let began = performance.now();
  miser.boot(world);
  times.bootMs = performance.now() - began;
  began = performance.now();
  // Mounts the storage. Returns how octets cross the bridge: native, or base64 without attach.
  times.octets = miser.call('web-worker-notes:start', '/app.toml');
  times.startMs = performance.now() - began;
  jsBridge.connect((text) => miser.call('web-worker-notes:entry', text));
  postMessage({ ready: times });
  return miser;
}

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
    const answer = miser.call('web-worker-notes:entry', data);
    postMessage({ answer, ms: performance.now() - began });
  } catch (error) {
    postMessage({ failed: String(error) });
  }
};