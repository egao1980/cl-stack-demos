# web-worker-repl demo: a Common Lisp REPL in a browser tab

`harness-demos-web-worker-repl` is a REPL as a [`ui-protocol`](https://github.com/egao1980/ui-protocol) program ([cl-stack#1483](https://github.com/egao1980/cl-stack/issues/1483)). The Lisp image (Miser in WebAssembly) runs in a web worker with its compiler. There is no server behind the page, and it can be installed and starts offline.

| Piece | Here it |
|---|---|
| `cl-stack-web-worker` 0.5.0 | answers the page's messages |
| `concurrency-protocol` 0.5.0 | runs the evaluator in a thread of its own, a fiber, which can wait in a stop |
| `ui-protocol` 0.29.1 | the program: transcript, debugger, input |
| `ui-wire` 0.16.0 | carries the tree to the page; its JavaScript view draws it as DOM |
| `app-package-backend-pwa` 0.2.0 | writes the page, manifest, icons, worker and service worker, and keeps the saved image in the browser |

[Video](repl.mp4) (38 s): a definition and its use, output, the history, an error whose restarts are buttons, `(loop)` ended from the page, a start with the server stopped, an image saved and there again after a reload and after `(loop)`. Output: [`demo-output.txt`](demo-output.txt).

## What it does

- **Forms.** Enter evaluates all forms of the line. A form that does not end yet waits for the next line. Definitions, `*`, `+`, `/` and the package stay for the next form.
- **Transcript.** Each form with its output, its values, and the conditions it stopped at. The last 40 entries.
- **Debugger.** A condition that nobody handles stops the evaluation. The form waits with its stack, each restart is a button, and more forms can be evaluated meanwhile, which may stop too. A restart that takes a value (`use-value`, `store-value`) is enabled when its field has a form.
- **History.** The arrow keys, or the two buttons on a telephone. The browser keeps the last 200 forms.
- **Image.** *Save the image* keeps the whole running Lisp in the browser. A reload starts from it.

## A form that does not end

Lisp computes in the worker's only thread and takes no message while it does, so no button drawn by Lisp could stop `(loop)`. The page knows when an evaluation began. After one second it shows a bar with a button that ends the worker and starts another Lisp:

- with a saved image, from that image. What you defined after saving is lost.
- without one, a new world. **Everything you defined is lost.**

The bar says which, and so does the new transcript. The history is still there.

## The saved image

`(miser-exe:save-the-world path)` writes the running world to a file of the virtual machine. The worker packs it with gzip and keeps it in the origin private file system. Nothing is uploaded. Definitions, variables, instances, the package, `*`, `+`, `/`, the transcript and the history are in it.

| | |
|---|---|
| A reload, offline too | starts from the saved image without asking. The line under the examples says so, with its time and size |
| *Start a new world* | starts the shipped one, and keeps the image. *Use the saved image* goes back |
| *Forget the saved image* | deletes it |
| While a form is evaluated or the debugger is open | saving is refused: the waiting form would be lost |
| A new version of the page | the image cannot be used, and the page says so. An image fits one build |
| A damaged image | the shipped world starts, with the reason |
| An image that hangs at its start | after 5 seconds the bar offers a new world |
| A save that is cut off, or a full disk | the image before it stays. The browser needs room for two |
| Two tabs | the first has the image. The second starts a new world and cannot save |
| No storage, as in some private windows | the page says that it cannot save |

Not in an image: files you wrote in the virtual machine, and threads and timers you started.

The saved world must not hold the old event loop, bridge and `ui-protocol` run. `save` in [`src/run.lisp`](src/run.lisp) sets their variables to `nil` while it writes, and `start` makes them anew around the kept model and evaluator session.

## Run it

```sh
MISER_DIR=<checkout of egao1980/miser> BROWSER='/Applications/Google Chrome.app/Contents/MacOS/Google Chrome' ./run.sh
node ../web-worker-pwa/web/serve.js work/packages/lisp-repl-0.1.0-pwa 8497     # http://127.0.0.1:8497/
```

Needs `cl-repo` 0.59.0, Node.js 22, `ffmpeg`, and Miser at `ef29d48` after `make release` and, with Emscripten 4.0.20, `make wasm wasm-worker`. Miser's `asdf.lisp` belongs in `build/libraries/miser-asdf/`. The first build takes four minutes, later ones 15 seconds.

`run.sh` tests, builds, packages, and uses the package under Node.js and in a headless browser with a new profile. It fails if a file of the package names the build machine. It makes the video from the browser's frames:

```sh
ffmpeg -y -framerate 8 -i work/frames/f%04d.png -vf scale=900:-2 -c:v libx264 -pix_fmt yuv420p -crf 30 -movflags +faststart repl.mp4
```

## Layout

- [`src/evaluator.lisp`](src/evaluator.lisp): one thread that reads, evaluates and prints. It takes requests from a queue and reports events. In a stop it goes on taking requests, until one is a restart.
- [`src/program.lisp`](src/program.lisp): the `ui-protocol` program. It sends requests and shows events, and knows no thread and no browser.
- [`src/run.lisp`](src/run.lisp): both of them in a web worker.
- [`web/page.js`](web/page.js): what only the page can do: keep the history, pass on what Lisp asks about the image, end the world, arrow keys.
- [`packaging/`](packaging/): the world with `cl-repo bundle --target emscripten/wasm32`, then the package.

The stack has a debugger pane, `ui-protocol/debugger`, and it is the model of this one. It shows the stops of a `ui-protocol` run and not those of an evaluation. `repl-protocol` reaches a Lisp over a socket. So the evaluator is part of the demo.

## Tests

| Level | Count |
|---|---|
| SBCL: the evaluator and the program, `cl-repo test` | 23 |
| Node.js, the package ([`web/node-test.js`](web/node-test.js)): forms, stops in stops, stack exhaustion, `break`, an image saved and started in another process | 24 |
| Headless Chrome, the package ([`web/check.js`](web/check.js)): typing, keys, buttons, `(loop)`, offline, a telephone's screen, the saved image and all rows of its table but the last | 38 |

## Measured

Headless Chrome 160 on macOS, Apple silicon, server on the same machine, from the committed run. Times vary.

| | |
|---|---|
| Sent on a first visit, 23 files | 10.5 MB, of which the gzipped world 10.3 MB (36.3 MB unpacked) |
| WebAssembly memory | 72 MiB |
| First visit: Lisp ready / REPL drawn | 222 / 279 ms |
| From the cache, median of 9 | 166 / 214 ms |
| Server stopped, median of 9 | 158 / 205 ms |
| From the saved image, server stopped, median of 9 | 147 / 188 ms |
| The saved image | 8.2 MB (36.6 MB unpacked) |
| *Save the image*, until it is in the file, median of 5 | 0.6 s, of which 0.15 s in Lisp (Node.js) |
| WebAssembly memory after a save / after the reload | 124 (Node.js) / 72 MiB |
| From Enter to the drawn value of `(list 1)`, 1 to 10 entries / 30 to 40 | 39 / 41 ms |
| One key press in Lisp (Node.js) | 12 ms |
| After *Stop it*, until a new world or the saved one is drawn | 2.2 s: the browser frees the storage of the ended worker late |

The world keeps the compiler, so strip level 1 is the highest that works:

| Strip level | `app.mir.gz` | `eval` |
|---|---|---|
| 0 | 11.7 MB | yes |
| 1, used here | 10.3 MB | yes |
| 2 | 9.2 MB | no |

## Limits

- Output appears when the evaluation ends or stops, not while it runs.
- `(signal 'some-error)` with no handler should return `nil`. Here it stops: the thread's own handler would end the thread otherwise ([miser#99](https://github.com/egao1980/miser/issues/99)).
- No backtrace.
- A saved image is lost with each new version of the page.
- Saving takes another 50 MiB of memory, which the tab gives back at the next reload.
