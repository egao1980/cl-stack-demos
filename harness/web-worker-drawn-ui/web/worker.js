// The Lisp side of the page: a web worker with Miser's VM and the application's world.
//
// The page's first message is { start: { config, canvas } }, CANVAS an OffscreenCanvas that
// Lisp draws on as "main". After that each message { call } is the text of a call of Lisp.
// What comes back: { ready } once, { answer } for each call, { note } for what Lisp tells
// the host in the page (rendered-ui.js), { failed } when the image did not start or broke.
importScripts('miser-worker.js', 'js/modules.js'); // modules.js loads the files of (js-modules)

renderedUi.install(jsBridge, (note) => postMessage({ note }));

async function bytes(name) {
  const response = await fetch(name);
  if (!response.ok) throw new Error(`${name}: HTTP ${response.status}`);
  return new Uint8Array(await response.arrayBuffer());
}

async function start({ config = {}, canvas }) {
  webWorkerHost.config = config;
  htmlCanvas.attach('main', canvas);
  const [miser, world, settings] = await Promise.all([
    createMiser({
      print: (line) => console.log(line),
      printErr: (line) => console.error(line),
      hostFunctions: jsBridge.hostFunctions,
    }).then((vm) => jsBridge.attach(vm)),
    bytes('app.mir'),
    bytes('app.toml'),
  ]);
  miser.FS.writeFile('/app.toml', settings);
  const before = performance.now();
  miser.boot(world);
  miser.call('web-worker-drawn-ui:start', '/app.toml');
  jsBridge.connect((text) => miser.call('web-worker-drawn-ui:entry', text));
  postMessage({ ready: { bootMs: performance.now() - before } });
  return miser;
}

let lisp = null; // promise of the VM

onmessage = async ({ data }) => {
  try {
    if (data.start) {
      lisp = start(data.start);
      await lisp;
    } else if (data.memory) {
      postMessage({ memoryMiB: (await lisp).HEAPU8.length / 1048576 });
    } else {
      // '' is no answer yet: it comes later, through answer.post
      const answer = (await lisp).call('web-worker-drawn-ui:entry', data.call);
      if (answer) postMessage({ answer });
    }
  } catch (error) {
    postMessage({ failed: String(error) });
  }
};
