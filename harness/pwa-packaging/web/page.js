// page.js -- The application's own script. The program and its user interface are in Lisp:
// this draws the tree that comes over ui-wire and sends back what the person does. Starting
// the worker, keeping the application for a start with no network and the word of a new
// version are in pwa.js.
'use strict';

// What check.js reads. boardMs: when a board was first on the page.
window.results = { readyMs: null, boardMs: null, memoryMiB: null, octets: null,
                   fromCache: !!navigator.serviceWorker?.controller };
const app = document.getElementById('app');

const lisp = pwa.start({ board: { url: new URL('data/departures.json', location.href).href } });
const view = new WireView({ minor: 2, principal: 'page' });
const channel = WireView.portChannel((text) => lisp.call('wire', text).catch(console.error));

lisp.onpost = (text) => {
  channel.deliver(text);
  view.pump();
  if (app.querySelector('.ui-text')?.textContent.startsWith('Edition')) window.results.boardMs ??= performance.now();
};
lisp.ready.then(({ value, memoryMiB }) => {
  Object.assign(window.results, { readyMs: performance.now(), octets: value, memoryMiB });
});
WireDom.mount(view, app);
view.connect(channel);
