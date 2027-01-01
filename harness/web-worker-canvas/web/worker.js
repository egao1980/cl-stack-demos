// The Lisp side of the page: a web worker with Miser's VM and the application's world.
//
// The page's first message is { start: { config, canvases, pixelRatio, remote } }: CANVASES
// are OffscreenCanvases by name, transferred from the page, on which Lisp draws here; REMOTE
// names canvases that the page draws itself, from the batches this worker posts.
// After that: { id, call } is the text of a message for Lisp, { pixelRatio } a new device
// pixel ratio, { id, pixels } asks for the pixels of a canvas (the tests read them).
// What comes back: { ready } once, { id, answer, ms } for each call, { note } for what Lisp
// tells the page, { draw } a batch for a remote canvas, { failed } when the image did not
// start or broke.
importScripts('miser-worker.js', 'js/modules.js'); // modules.js loads the files of (js-modules)

jsBridge.register('page.post', (note) => { postMessage({ note }); return null; });

const held = {}; // name -> the OffscreenCanvas

async function bytes(name) {
  const response = await fetch(name);
  if (!response.ok) throw new Error(`${name}: HTTP ${response.status}`);
  return new Uint8Array(await response.arrayBuffer());
}

async function start({ config = {}, canvases = {}, pixelRatio = 1, remote = {} }) {
  webWorkerHost.config = config;
  for (const [name, canvas] of Object.entries(canvases)) {
    held[name] = canvas;
    htmlCanvas.attach(name, canvas, { pixelRatio });
  }
  for (const [name, size] of Object.entries(remote)) {
    htmlCanvas.attachRemote(name, (batch) => postMessage({ draw: batch }), size);
  }
  const [miser, world, settings] = await Promise.all([
    createMiser({
      print: (line) => console.log(line),
      printErr: (line) => console.error(line),
      hostFunctions: jsBridge.hostFunctions,
    }).then((vm) => jsBridge.attach(vm)), // pixels go straight to and from the VM's memory
    bytes('app.mir'),
    bytes('app.toml'),
  ]);
  miser.FS.writeFile('/app.toml', settings);
  const before = performance.now();
  miser.boot(world);
  miser.call('web-worker-canvas:start', '/app.toml');
  jsBridge.connect((text) => miser.call('web-worker-canvas:entry', text));
  postMessage({
    ready: {
      bootMs: performance.now() - before,
      memoryMiB: miser.HEAPU8 ? miser.HEAPU8.length / 1048576 : null,
      fontFace: typeof FontFace === 'function' && typeof self.fonts === 'object',
      animationFrame: typeof requestAnimationFrame === 'function',
    },
  });
  return miser;
}

let lisp = null; // promise of the VM

onmessage = async ({ data }) => {
  try {
    if (data.start) {
      lisp = start(data.start);
      await lisp;
      return;
    }
    const miser = await lisp;
    if (data.pixelRatio) {
      for (const name of Object.keys(held)) htmlCanvas.setPixelRatio(name, data.pixelRatio);
    } else if (data.pixels) {
      const canvas = held[data.pixels];
      const image = canvas.getContext('2d').getImageData(0, 0, canvas.width, canvas.height);
      postMessage({ id: data.id, pixels: { width: image.width, height: image.height, data: image.data.buffer } }, [image.data.buffer]);
    } else {
      const before = performance.now();
      const answer = miser.call('web-worker-canvas:entry', data.call);
      postMessage({ id: data.id, answer, ms: performance.now() - before });
    }
  } catch (error) {
    postMessage({ id: data.id, failed: String(error) });
  }
};
