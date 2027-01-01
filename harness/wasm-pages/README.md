# wasm-pages: two static pages with Common Lisp in a web worker

Two pages with no server behind them ([cl-stack#1483](https://github.com/egao1980/cl-stack/issues/1483)). In each, a web worker holds a Common Lisp image in WebAssembly: [Miser](https://github.com/coalton-lang/miser) (the `egao1980/miser` fork at a pinned commit), interpreter only, with a saved world. Each is a small PWA: a manifest and a service worker, so it starts with no network and can be installed.

| Page | What it is | Video |
|---|---|---|
| `repl/` | A one-line REPL. A form goes to the worker as text; what it printed, its values or its condition come back. The evaluator is kept in the world, so `defun`, `defclass` and the rest work at the prompt. | [repl.mp4](repl.mp4) |
| `todo/` | A `ui-protocol` program (a to-do list: model, update, view) on a headless run, behind the run end of `ui-wire`, all in the worker. The page is a view end of the wire in JavaScript: it draws the tree it is sent as DOM and sends back events. | [todo.mp4](todo.mp4) |

They are published with a post on the blog: [the REPL](https://egao1980.github.io/cl-blog/wasm-repl/), [the to-do list](https://egao1980.github.io/cl-blog/wasm-todo/).

The pages follow the study [wasm-worker](../wasm-worker/) ([wasm-pwa.md](https://github.com/egao1980/cl-stack/blob/main/docs/capabilities/wasm-pwa.md)), and `vm/worker_main.c` is its shim, copied: Miser's `main.c` loads a world, calls it once and exits, and a worker needs the world kept ([miser#80](https://github.com/egao1980/miser/issues/80) asks for this in the VM).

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
- Interpreter only (no JIT in WebAssembly). An event of the to-do list costs about 20 ms in Lisp; `(reduce #'+ (loop for i below 100000 collect i))` takes about 40 ms.
- Files are in memory only, and nothing is stored: a reload starts the image again.
- A form that does not end blocks the worker: reload the page. The REPL has no debugger and no restarts.

## Measured

On the build machine, headless Edge, served by `tools/serve.js` with brotli where a static host would compress. All of it is in `demo-output.txt` and `measurements/*.json`.

| | `repl/` | `todo/` |
|---|---|---|
| Download, first visit | 1.17 MB | 2.28 MB |
| of it the world, gzip (unpacked in the worker) | 1.04 MB (3.8 MB unpacked) | 2.14 MB (9.6 MB unpacked) |
| of it the VM, `miser.wasm` + `miser.js`, brotli | 124 kB | 124 kB |
| First answer / first tree after page start, cold | 120 ms | 484 ms |
| from the service worker's cache | 89 ms | 389 ms |
| with the server stopped | 84 ms | 410 ms |
| WebAssembly memory | 66.2 MiB | 72.7 MiB |
| One call | 0.3 ms for `(+ 1 2)` | 20 ms for an event (median of 16) |

The to-do world is saved at stripping level 3, the most the saver strips; unstripped it is 34.7 MB, 7.8 MB gzip. The REPL world keeps the evaluator. Loading `ui-protocol` and `ui-wire` through ASDF on the wasm VM under Node takes about three minutes of the build. Times vary from run to run by some tens of milliseconds; these are the committed run.

## Build

```powershell
pwsh build.ps1 -Miser <checkout of egao1980/miser> [-Publish <a static directory>]
```

Needs Docker, `cl-repo`, Node 20 or later, Edge or Chrome, `ffmpeg`. Nothing is installed: Emscripten 4.0.20 and SBCL (Miser's bootstrap host) are in the container. The script exports Miser at the pinned commit, resolves the Lisp sources with `cl-repo sync`, builds the VM and the two worlds, runs the Node smoke test of both, checks the built files for the build machine's name and paths, drives both pages in the headless browser (`tools/measure.js`: first load, use, reload from the cache, reload with the server stopped) and makes the two videos from the frames:

```powershell
ffmpeg -y -framerate 8 -i work/out/frames-todo/f%04d.png -vf scale=900:-2 -c:v libx264 -pix_fmt yuv420p -crf 30 -movflags +faststart todo.mp4
```

`-Publish` copies the two sites to `<dir>/wasm-repl` and `<dir>/wasm-todo`. To check a published copy: `node --experimental-websocket tools/measure.js todo work/out/site work/out --url https://egao1980.github.io/cl-blog/wasm-`.

## Layout

- `docker/`: the toolchain image, the build of Miser (`build-miser.sh`), the build of the worlds and sites (`build-pages.sh`).
- `vm/`: what both pages share. `worker_main.c`; `worker.js` (boots the world on the first message, then one call per message: the request and the answer cross as two files in Emscripten's in-memory file system); `sw.js` (a cache named after the build, and only this app's caches are dropped on an update).
- `repl/`, `todo/`: the Lisp of each world (`app.lisp`), the page, the manifest and the icon.
- `world/load-libs.lisp`: loads `ui-protocol`, its headless run and `ui-wire` through ASDF on the wasm VM.
- `tools/`: `node-smoke.js`, `serve.js`, `measure.js`.

## Found

- A world file is of no type a static host knows, so it is sent uncompressed. The build gzips it and the worker unpacks it with `DecompressionStream`; the cost is brotli's better ratio (1.46 MB against 2.14 MB for the to-do world).
- A leaf widget that owns its inner elements must not have its children placed: the first draft of `dom-view.js` emptied every field. Fixed before the release; the Node smoke test does not see the DOM, the browser run does.
