# web-worker-app demo: a Lisp application on the web-worker facade

`harness-demos-web-worker-app` shows **cl-stack-web-worker 0.4.2**, **js-bridge-protocol 0.2.0** ([cl-stack#1478](https://github.com/egao1980/cl-stack/issues/1478)) and **js-bridge-backend-miser 0.2.0** ([cl-stack#1505](https://github.com/egao1980/cl-stack/issues/1505)) from GHCR: the facade for an application that runs as a Common Lisp image in a web worker, and the bridge between that image and JavaScript.

The application is [`src/app.lisp`](src/app.lisp): four operations the page can call, `main`, and `start` and `entry` for JavaScript. It names the facade and protocols only, no backend and no Lisp implementation. It runs in two places:

| | The page is | Output |
|---|---|---|
| **In a browser** | [`web/index.html`](web/index.html); the Lisp image is Miser in WebAssembly, in a web worker | [`browser-output.txt`](browser-output.txt), [video](web-worker-app.mp4) (15 s) |
| **On any Lisp** | the loopback bridge of `js-bridge-protocol`; the tour is [`src/demo.lisp`](src/demo.lisp) | [`demo-output.txt`](demo-output.txt), SBCL 2.6.11 on Windows x64 |

## In a browser

```powershell
cd harness/web-worker-app
pwsh build.ps1 -Miser <checkout of egao1980/miser>      # two minutes, once
node ../wasm-worker/hello/serve.js work/out/site 8480
```

Then open <http://127.0.0.1:8480/>. The page has to come over HTTP: a browser starts no web worker from a file, and the page says so when it is opened as one.

`build.ps1` needs Docker, `cl-repo`, Node 20, Edge or Chrome and `ffmpeg`. It uses the toolchain container and the server of the neighbour [`wasm-worker/`](../wasm-worker/), and does it all: builds the VM at a pinned commit of Miser, loads the application through ASDF on the wasm VM and saves the world stripped to level 3 ([`web/build-site.sh`](web/build-site.sh)), tests the site's files under Node.js ([`web/node-test.js`](web/node-test.js)), drives the page in a headless browser ([`web/measure.js`](web/measure.js)) and makes the video from its frames.

What the page shows: a call to Lisp (`greet`, with the greeting from the page's configuration), Lisp calling JavaScript (`title`), a timer whose result is a later message (`remind`), a condition as an answer (`order`), and the log records, which also go to the worker's console.

| Measured in headless Edge 159 | |
|---|---|
| Download, first visit, brotli | 957 kB; of it the world 818 kB (4.9 MB unpacked), the VM 124 kB |
| First answer after the page started | 143 ms; of it 22 ms to boot the world, 12 ms for `start-app` |
| WebAssembly memory | 24.1 MiB |
| One call, page to Lisp and back (median of 50) | 0.3 ms |
| One timer of 0 ms, from the page's message to the log record of its callback (median of 20) | 1 ms |

Times vary from run to run by some tens of milliseconds; these are the committed run ([`measurements.json`](measurements.json)).

**How the JavaScript gets there.** Each loaded Lisp system registers its script with `register-js-module`. `web/world.lisp` writes the list of `(js-modules)`, `build-site.sh` copies the files to `js/` and writes `js/modules.js`, which loads them, `js-bridge.js` first. [`web/worker.js`](web/worker.js) then registers the application's own two functions.

**Octets.** `worker.js` calls `jsBridge.attach` with the VM, so octets cross the bridge through the VM's memory and not as base64. This application sends none; `start` returns what Lisp says of the bridge (`bridge-octets-p`), and both test runs check that it is `native`. [`http-fetch/`](../http-fetch/) moves real ones.

## On any Lisp

```bash
cd harness/web-worker-app
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require :asdf)' \
  --eval '(asdf:load-system :harness-demos-web-worker-app)' \
  --eval '(uiop:quit (if (harness-demos-web-worker-app:run-demos) 0 1))'
```

On Windows with Roswell, put `ros +Q run` in place of `sbcl`. `run-demos` returns NIL if any check fails.

## What each section of that run shows

1. **Start.** `start-app` fills the bridge, the event backend (`"web-worker"`) and the console log backend, and loads the configuration: [`app.toml`](app.toml), then the page's values (`config.get`), which win. An array in the page's values is left out with the warning `page-value-ignored`. `storage-settings` says where storage would be mounted.
2. **The page calls Lisp.** A `call` message for the operation `greet`; the answer carries the id and the value, built with a configuration value the page set.
3. **Lisp calls JavaScript.** The operation `title` reads and sets the page's title with `js-call` and logs a record, which arrives as one `console.log` call.
4. **A timer is a later message.** `remind` sets a timer with `event-protocol:sleep*` and answers at once. The callback runs when the page's `result` message for `timer.set` comes in.
5. **Failures.** A failing operation, an unknown operation and text that is no message are each answered with the condition's name and report, and logged at `error`. On the Lisp side a JavaScript function the page lacks is `js-function-missing` with `use-value` and `retry`; no bridge is `no-js-bridge`.
6. **One thread.** `run` with a timer outstanding signals `event-would-block` (restart `continue`); `register-io` and `submit` signal `unsupported-operation`, and `continue` on `submit` runs the thunk on the loop.
7. **What may load.** `cl-stack-web-worker/load-policy`: the facade's own closure refuses nothing; `process-backend-uiop` is forbidden with feedback, permitted on a target that provides processes; `assert-loadable` on an application that names it signals `system-not-loadable` with the explanation of `policy-protocol`.

## Notes

- `cl-stack-config:load-config` takes an empty `:environ` as not given ([cl-stack-config#22](https://github.com/egao1980/cl-stack-config/issues/22)). SBCL then reads the process environment; the world in the worker signals `config-error`. The facade passes `:env nil` as well.
- A timer whose bridge came from the `use-value` restart of `no-js-bridge` is not canceled in JavaScript ([js-bridge-protocol#2](https://github.com/egao1980/js-bridge-protocol/issues/2)): it runs out, its message arrives, the callback does not run. `web/node-test.js` shows both.
- The facade depends on `js-bridge-backend-miser` on Miser only, and cl-repo resolves for the Lisp it runs on, so the `.asd` here names it ([cl-repository#657](https://github.com/egao1980/cl-repository/issues/657)).
