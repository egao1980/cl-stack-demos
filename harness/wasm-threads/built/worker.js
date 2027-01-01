// The built VM in a web worker: miser-worker-threads.js on a cross-origin isolated
// page, else what ?vm= asks for. Each message {id, op, ...} gets one {id, ...} back.
let miser = null;
const lines = [];
const probe = (take) => { try { take(); return 'taken'; } catch (error) { return `${error.name}`; } };

const operations = {
  async start({ vm, world, threads }) {
    const t0 = performance.now();
    importScripts(vm);
    const bytes = fetch(world).then((response) => response.arrayBuffer());
    const print = (line) => lines.push(line.replace(/\x1b\[\d*m/g, ''));
    const thread = self.name;
    miser = await createMiser({ threads, print, printErr: print,
      hostFunctions: { same: (text) => text, where: (text) => `${text}, on ${self.name}` } });
    const runtimeMs = performance.now() - t0;
    miser.boot(await bytes);
    return { runtimeMs, readyMs: performance.now() - t0 };
  },
  call({ name, argument }) {
    const t0 = performance.now();
    const value = miser.call(name, argument);
    return { value, ms: performance.now() - t0 };
  },
  memory: () => ({ bytes: miser.HEAPU8.length }),
  lines: () => ({ lines: lines.splice(0) }),
  // Which browser functions take a view of the memory that the threads share.
  async views() {
    const view = miser.HEAPU8.subarray(1024, 1040);
    const taken = {
      'TextDecoder.decode': probe(() => new TextDecoder().decode(view)),
      'TextEncoder.encodeInto': probe(() => new TextEncoder().encodeInto('', view)),
      'crypto.getRandomValues': probe(() => crypto.getRandomValues(new Uint8Array(view.buffer, 1024, 0))),
      'new Blob': probe(() => new Blob([view])),
      'new Response': probe(() => new Response(view)),
      'new Request, body': probe(() => new Request('/', { method: 'POST', body: view })),
      'new ImageData': probe(() => new ImageData(new Uint8ClampedArray(view.buffer, 1024, 16), 2, 2)),
      'WebSocket.send': probe(() => {
        const socket = new WebSocket(`ws://${location.host}/none`);
        try { socket.send(view); } catch (error) { if (error.name !== 'InvalidStateError') throw error; } finally { socket.close(); }
      }),
      'postMessage': probe(() => new MessageChannel().port1.postMessage(view)),
      'slice, then TextDecoder': probe(() => new TextDecoder().decode(view.slice())),
    };
    try { await crypto.subtle.digest('SHA-256', view); taken['crypto.subtle.digest'] = 'taken'; } catch (error) { taken['crypto.subtle.digest'] = error.name; }
    return { shared: !(miser.HEAPU8.buffer instanceof ArrayBuffer), taken };
  },
};

onmessage = async ({ data: { id, op, ...rest } }) => {
  try {
    postMessage({ id, ...await operations[op](rest) });
  } catch (error) {
    postMessage({ id, error: error.message ?? String(error), ended: error.ended });
  }
};
