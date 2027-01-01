# wasm-pages: two static pages with Common Lisp in a web worker

Two pages with no server behind them ([cl-stack#1483](https://github.com/egao1980/cl-stack/issues/1483)). In each, a web worker holds a Common Lisp image in WebAssembly: [Miser](https://github.com/coalton-lang/miser) (the `egao1980/miser` fork at a pinned commit), interpreter only, with a saved world. Each is a small PWA: a manifest and a service worker, so it starts with no network and can be installed.

| Page | What it is | Video |
|---|---|---|
| `repl/` | A one-line REPL. A form goes to the worker as text; what it printed, its values or its condition come back. The evaluator is kept in the world, so `defun`, `defclass` and the rest work at the prompt. | [repl.mp4](repl.mp4) |
| `todo/` | A `ui-protocol` program (a to-do list: model, update, view) on a headless run, behind the run end of `ui-wire`, all in the worker. The page is a view end of the wire in JavaScript: it draws the tree it is sent as DOM and sends back events. | [todo.mp4](todo.mp4) |

They are published with a post on the blog: [the REPL](https://egao1980.github.io/cl-blog/wasm-repl/), [the to-do list](https://egao1980.github.io/cl-blog/wasm-todo/).

The pages follow the study [wasm-worker](../wasm-worker/) ([wasm-pwa.md](https://github.com/egao1980/cl-stack/blob/main/docs/capabilities/wasm-pwa.md)). The published copies were built with the study's own shim around the VM and need 66 and 73 MiB of memory; since `make wasm-worker` of the Miser fork the demo uses that VM.

## What the to-do page exercises

| Part | Where |
|---|---|
| A `ui-protocol` program: `ui-init`, `ui-update`, `ui-view`, with `window`, `heading`, `stack`, `text-input`, `button`, `checkbox`, `progress` and `text` | `todo/app.lisp` |
| A headless run stepped by hand, once per message: no thread, no timer | `exchange` in `todo/app.lisp` |
| `ui-wire` 0.16.0: the run end on a post channel (`make-post-channel`, `post-channel-deliver`, `wire-pump`) | the same |
| The wire: `hello`, `welcome`, a `tree` frame, `ack`, `events` with ids, `results`, `ops` frames with `seen`, the rules of each handler | the wire log on the page; `demo-output.txt` |
| The commit round trip: an event names the commit it was made at; the run applies it, commits, and the frame says which event it has seen | the same |
| The failure path: an event on a node with no handler is refused with `no-handler` and its text; a Lisp error in the worker comes back as a line the page shows | `tools/node-smoke.js` |
| The view end in JavaScript (`wire-view.js`) and its DOM drawer (`dom-view.js`), both from the ui-wire package | `todo/index.html` |

Not shown: `wire-view.js` passes the 49 view scripts of ui-wire's conformance suite, which is checked in ui-wire's own CI. `dom-view.js` draws a part of the vocabulary (ui-wire's README lists it); tables, trees, menus, tabs, dialogs and layout rectangles are not drawn. The REPL as a `ui-protocol` program is [`web-worker-repl/`](../web-worker-repl/).

## What does not work

- No threads, no sockets, no programs: Miser on `wasm32` has none. The run is stepped once per message, so nothing in the program can happen on a timer.
- Interpreter only (no JIT in WebAssembly). An event of the to-do list costs about 8 ms in Lisp; `(reduce #'+ (loop for i below 100000 collect i))` takes about 23 ms (Apple silicon).
- Files are in memory only, and nothing is stored: a reload starts the image again.
- A form that does not end blocks the worker: reload the page. The REPL has no debugger and no restarts.

## Measured

Headless Chrome 160 on macOS arm64, served by `tools/serve.js` with brotli where a static host would compress. All of it is in `demo-output.txt` and `measurements/*.json`.

| | `repl/` | `todo/` |
|---|---|---|
| Download, first visit | 1.27 MB | 2.31 MB |
| of it the world, gzip (unpacked in the worker) | 1.14 MB | 2.17 MB |
| of it the VM, `miser-worker.wasm` + `miser-worker.js`, brotli | 123 kB | 123 kB |
| First answer / first tree after page start, cold | 54 ms | 157 ms |
| from the service worker's cache | 27 ms | 145 ms |
| with the server stopped | 28 ms | 141 ms |
| WebAssembly memory | 23.6 MiB | 29.9 MiB, 35.9 after use |
| One call | 0.1 ms for `(+ 1 2)` | 7.5 ms for an event (median of 16) |

The to-do world is saved at stripping level 3. The REPL world is saved at level 1, which keeps the compiler and drops docstrings and source locations; it contains ASDF, because `cl-repo` loads every system with it. Loading `ui-protocol` and `ui-wire` on the wasm VM under Node takes about three minutes of the build. Times vary from run to run by some tens of milliseconds; these are the committed run.

## Build

On macOS or Linux, on a built Miser checkout ([`build.sh`](build.sh) says what it needs):

```sh
MISER=<checkout of egao1980/miser> ./build.sh      # VIDEO=1 makes the two videos too
```

[`cl-repo bundle --target emscripten/wasm32`](https://github.com/egao1980/cl-repository/blob/main/docs/reference.md#build-for-another-platform) builds each world from its system in [`harness-demos-wasm-pages.asd`](harness-demos-wasm-pages.asd). Then `tools/build-site.sh` puts the two sites together and checks them and the worlds for the build machine's name and paths, `tools/node-smoke.js` tests both under Node, and `tools/measure.js` drives both pages in a headless browser: first load, use, reload from the cache, reload with the server stopped.

On Windows, with Docker, `cl-repo`, Node 20 or later, and Edge or Chrome:

```powershell
pwsh build.ps1 -Miser <checkout of egao1980/miser> [-Video] [-Publish <a static directory>]
```

There `cl-repo` exports the Lisp sources and the container of [`wasm-worker/`](../wasm-worker/) builds the worlds, because `bundle --target` fails on Windows ([cl-repository#672](https://github.com/egao1980/cl-repository/issues/672)). This script was changed with `build.sh` and has not been run since.

`-Publish` copies the two sites to `<dir>/wasm-repl` and `<dir>/wasm-todo`. To check a published copy: `node --experimental-websocket tools/measure.js todo work/out/site work/out --url https://egao1980.github.io/cl-blog/wasm-`.

## Layout

- `vm/`: what both pages share. `worker.js` boots the world on the first message, then makes one call of Lisp per message, `miser.call(name, text)`; `sw.js` has a cache named after the build, and only this app's caches are dropped on an update.
- `repl/`, `todo/`: the Lisp of each world (`app.lisp`), the page, the manifest and the icon.
- `tools/`: `build-site.sh`, `node-smoke.js`, `serve.js`, `measure.js`.

## Found

- The service worker filled the cache of a new build from the browser's own copies, which GitHub Pages lets it keep for ten minutes. Who had just been on the page kept the old worker and world in the new cache ([#764](https://github.com/egao1980/cl-stack-demos/issues/764)). It asks the server now.
- A world file is of no type a static host knows, so it is sent uncompressed. The build gzips it and the worker unpacks it with `DecompressionStream`; the cost is brotli's better ratio (1.46 MB against 2.14 MB for the to-do world).
- A leaf widget that owns its inner elements must not have its children placed: the first draft of `dom-view.js` emptied every field. Fixed before the release; the Node smoke test does not see the DOM, the browser run does.
