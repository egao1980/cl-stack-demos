// wire.js -- Loaded by the worker: the JavaScript function that Lisp calls with a frame of
// its user interface. The page gets it as lisp.onpost.
jsBridge.register('page.wire', (text) => { postMessage({ post: text }); return null; });
