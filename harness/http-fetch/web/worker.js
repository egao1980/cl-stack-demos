// The Lisp side of the page: a web worker with Miser's VM and the application's world.
//
// The page's first message is the application's configuration. Every other is the text of a
// message for Lisp, answered with { answer, ms }. What comes besides: { ready } once,
// { show } for a line of the streamed response, { failed } when the image did not start.
importScripts('miser-worker.js', 'js/modules.js'); // modules.js loads the files of (js-modules)

jsBridge.register('page.show', (text) => { postMessage({ show: text }); return null; });

async function bytes(name) {
  const response = await fetch(name);
  if (!response.ok) throw new Error(`${name}: HTTP ${response.status}`);
  return new Uint8Array(await response.arrayBuffer());
}

async function start(config) {
  webWorkerHost.config = config;
  const [miser, world, settings] = await Promise.all([
    createMiser({
      print: (line) => console.log(line),
      printErr: (line) => console.error(line),
      hostFunctions: jsBridge.hostFunctions,
    }).then((vm) => jsBridge.attach(vm)), // bodies go straight to and from the VM's memory
    bytes('app.mir'),
    bytes('app.toml'),
  ]);
  miser.FS.writeFile('/app.toml', settings);
  miser.boot(world);
  miser.call('http-fetch-app:start', '/app.toml');
  jsBridge.connect((text) => miser.call('http-fetch-app:entry', text));
  postMessage({ ready: true });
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
    postMessage({ answer: miser.call('http-fetch-app:entry', data), ms: performance.now() - began });
  } catch (error) {
    postMessage({ failed: String(error) });
  }
};
