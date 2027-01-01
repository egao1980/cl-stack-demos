# web-worker-repl demo: a Common Lisp REPL in a browser tab

`harness-demos-web-worker-repl` is a REPL as a [`ui-protocol`](https://github.com/egao1980/ui-protocol) program ([cl-stack#1483](https://github.com/egao1980/cl-stack/issues/1483)). The Lisp image (Miser in WebAssembly) runs in a web worker with its compiler. There is no server behind the page, and it can be installed and starts offline.

| Piece | Here it |
|---|---|
| `cl-stack-web-worker` 0.5.0 | answers the page's messages |
| `concurrency-protocol` 0.5.0 | runs the evaluator in a thread of its own, a fiber, which can wait in a stop |
| `ui-protocol` 0.29.1 | the program: transcript, debugger, input |
| `ui-wire` 0.16.0 | carries the tree to the page; its JavaScript view draws it as DOM |
| `app-package-backend-pwa` 0.1.0 | writes the page, manifest, icons, worker and service worker |

[Video](repl.mp4) (28 s): a definition and its use, output, the history, an error whose restarts are buttons, `(loop)` ended from the page, a start with the server stopped. Output: [`demo-output.txt`](demo-output.txt).

## What it does

- **Forms.** Enter evaluates all forms of the line. A form that does not end yet waits for the next line. Definitions, `*`, `+`, `/` and the package stay for the next form.
- **Transcript.** Each form with its output, its values, and the conditions it stopped at. The last 40 entries.
- **Debugger.** A condition that nobody handles stops the evaluation. The form waits with its stack, each restart is a button, and more forms can be evaluated meanwhile, which may stop too. A restart that takes a value (`use-value`, `store-value`) is enabled when its field has a form.
- **History.** The arrow keys, or the two buttons on a telephone. The browser keeps the last 200 forms.

## A form that does not end

Lisp computes in the worker's only thread and takes no message while it does, so no button drawn by Lisp could stop `(loop)`. The page knows when an evaluation began. After one second it shows a bar: *Stop it and start a new world*.

That ends the worker and starts a new Lisp. **Everything you defined is lost**, and the bar and the new transcript say so. The history is still there.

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
- [`web/page.js`](web/page.js): what only the page can do: keep the history, end the world, arrow keys.
- [`packaging/`](packaging/): the world with `cl-repo bundle --target emscripten/wasm32`, then the package.

The stack has a debugger pane, `ui-protocol/debugger`, and it is the model of this one. It shows the stops of a `ui-protocol` run and not those of an evaluation. `repl-protocol` reaches a Lisp over a socket. So the evaluator is part of the demo.

## Tests

| Level | Count |
|---|---|
| SBCL: the evaluator and the program, `cl-repo test` | 17 |
| Node.js, the package ([`web/node-test.js`](web/node-test.js)): forms, stops in stops, stack exhaustion, `break` | 12 |
| Headless Chrome, the package ([`web/check.js`](web/check.js)): typing, keys, buttons, `(loop)`, offline, a telephone's screen | 17 |

## Measured

Headless Chrome 160 on macOS, Apple silicon, server on the same machine, from the committed run. Times vary.

| | |
|---|---|
| Sent on a first visit, 23 files | 10.5 MB, of which the gzipped world 10.3 MB (36.3 MB unpacked) |
| WebAssembly memory | 72 MiB |
| First visit: Lisp ready / REPL drawn | 259 / 317 ms |
| From the cache, median of 9 | 164 / 212 ms |
| Server stopped, median of 9 | 156 / 203 ms |
| From Enter to the drawn value of `(list 1)`, 1 to 10 entries / 30 to 40 | 34 / 45 ms |
| One key press in Lisp (Node.js) | 13 ms |
| A new world after *Stop it*, until it is drawn | 1.1 s |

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
- The world lives in the tab. A reload starts a new one.
