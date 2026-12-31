// One Lisp image in a web worker (cl-stack#1499). The page starts two of these
// and hands each one end of a MessageChannel, so the images talk to each other
// without the page in between.
//
//   page -> worker   {init: {world, name, vm}} + the port to the peer
//                    {id, form}            a call; answered with {id, value, ms}
//                    {id, echo}            answered at once, Lisp not involved
//   worker -> peer   {ask, form}           answered with {ask, value}
//                    {ping}                answered with {pong}, Lisp not involved
//
// Lisp runs to completion on each message. A call that needs the peer ends its
// run with "ask ID FORM" (see app.lisp); this file carries FORM over the port
// and runs Lisp again with (:resume ID VALUE) when the answer is there.
let M = null;
let peer = null;
let nextAsk = 1;
const asks = new Map();   // ask number -> resolve
const pings = new Map();
const boot = {};

function run(request) {
  M.FS.writeFile('/req', request);
  M.ccall('miser_run', 'number', [], []);
  return M.FS.readFile('/resp', { encoding: 'utf8' });
}

function askPeer(form) {
  return new Promise((resolve) => {
    const ask = nextAsk++;
    asks.set(ask, resolve);
    peer.postMessage({ ask, form });
  });
}

// One call from the page, with as many trips to the peer as Lisp asks for.
async function call(form) {
  let response = run('(:call ' + form + ')');
  let hops = 0;
  for (;;) {
    const asked = /^ask (\d+) ([\s\S]*)$/.exec(response);
    if (!asked) return { value: response, hops };
    hops++;
    const theirs = await askPeer(asked[2]);
    response = theirs.startsWith('ok ')
      ? run('(:resume ' + asked[1] + ' ' + theirs.slice(3) + ')')
      : run('(:fail ' + asked[1] + ' ' + JSON.stringify(theirs) + ')');
  }
}

function onPeer(event) {
  const message = event.data;
  if (message.pong !== undefined) { pings.get(message.pong)(); pings.delete(message.pong); return; }
  if (message.ping !== undefined) { peer.postMessage({ pong: message.ping }); return; }
  if (message.value !== undefined) { asks.get(message.ask)(message.value); asks.delete(message.ask); return; }
  // The peer asks this image. Its value must not need a third image: one hop only.
  peer.postMessage({ ask: message.ask, value: run('(:call ' + message.form + ')') });
}

async function init({ world, name, vm }, port) {
  const t0 = performance.now();
  importScripts(vm);
  boot.scriptMs = performance.now() - t0;
  const bytes = fetch(world).then((r) => r.arrayBuffer());
  M = await createMiser({
    mainScriptUrlOrBlob: vm, // the pthreads build starts its thread workers from this script
    print: (line) => postMessage({ log: name + ': ' + line }),
    printErr: (line) => postMessage({ log: name + ': ' + line }),
  });
  boot.runtimeMs = performance.now() - t0;
  M.FS.writeFile('/app.mir', new Uint8Array(await bytes));
  const status = M.ccall('miser_boot', 'number', ['string'], ['/app.mir']);
  if (status !== 0) throw new Error('miser_boot returned ' + status);
  M.FS.unlink('/app.mir');
  boot.worldMs = performance.now() - t0;
  run('(:name ' + JSON.stringify(name) + ')');
  boot.readyMs = performance.now() - t0;
  peer = port;
  if (peer) peer.onmessage = onPeer;
  return boot;
}

onmessage = async (event) => {
  const { id, init: start, form, echo, pings: count } = event.data;
  try {
    if (start) {
      postMessage({ id, boot: await init(start, event.ports[0]) });
    } else if (echo !== undefined) {
      postMessage({ id, value: echo });
    } else if (count) {
      // Round trips to the peer worker and back with no Lisp at either end.
      const times = [];
      for (let i = 0; i < count; i++) {
        const t0 = performance.now();
        await new Promise((resolve) => { pings.set(i, resolve); peer.postMessage({ ping: i }); });
        times.push(performance.now() - t0);
      }
      postMessage({ id, times });
    } else {
      const t0 = performance.now();
      const answer = await call(form);
      postMessage({ id, ...answer, ms: performance.now() - t0, memoryMiB: M.HEAPU8.length / 1048576 });
    }
  } catch (error) {
    postMessage({ id, error: String(error && error.stack || error) });
  }
};
