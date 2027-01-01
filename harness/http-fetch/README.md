# http-fetch demo: HTTP requests from Lisp in a web worker

`harness-demos-http-fetch` shows **http-backend-fetch 0.3.0** ([cl-stack#1479](https://github.com/egao1980/cl-stack/issues/1479)) from GHCR: the `http-protocol` client backend for a Common Lisp image in a web worker. The browser makes the requests, through `XMLHttpRequest` for blocking ones and `fetch` for the others.

The application is [`src/app.lisp`](src/app.lisp). It calls `http:get` and `send-async` as on any other target, and names no backend: `cl-stack-web-worker` 0.5.1 sets it. It runs in two places:

| | The browser is | Output |
|---|---|---|
| **In a browser** | Edge or Chrome; the Lisp image is Miser in WebAssembly, in a web worker | [`browser-output.txt`](browser-output.txt), [video](http-fetch.mp4) |
| **On any Lisp** | the loopback bridge of `js-bridge-protocol`; the tour is [`src/demo.lisp`](src/demo.lisp) | [`demo-output.txt`](demo-output.txt), SBCL on macOS arm64 |

## In a browser

On macOS or Linux, on a built checkout of Miser ([`../wasm-worker/bundle.sh`](../wasm-worker/bundle.sh) says what it needs):

```sh
cd harness/http-fetch
MISER=<checkout of egao1980/miser> ./build.sh      # VIDEO=1 makes the video too
node web/serve.js work/out/site 8490
```

Then open <http://127.0.0.1:8490/>. The page has to come over HTTP: a browser starts no web worker from a file, and the page says so when it is opened as one. [`web/serve.js`](web/serve.js) also answers `/api/`, and serves the same API on port 8491 as another origin that allows no other page.

[`cl-repo bundle --target emscripten/wasm32`](https://github.com/egao1980/cl-repository/blob/main/docs/reference.md#build-for-another-platform) loads the application on the WebAssembly VM and saves its world; the `.asd` says which functions JavaScript calls and which file copies the JavaScript of the loaded systems ([`web/js-modules.lisp`](web/js-modules.lisp)). `build.sh` puts the page beside it ([`web/build-site.sh`](web/build-site.sh)) and drives it in a headless browser ([`web/measure.js`](web/measure.js)). The build fails when the site contains the name of the machine, of the user or a workspace path.

On Windows, `pwsh build.ps1 -Miser <checkout>` does it with Docker, `cl-repo`, Node 20 or later, and Edge or Chrome, in the toolchain container of the neighbour [`wasm-worker/`](../wasm-worker/). `bundle --target` fails there ([cl-repository#672](https://github.com/egao1980/cl-repository/issues/672)), so `cl-repo` only exports the sources and the container builds the world. It writes `browser-output-windows.txt` and `measurements-windows.json`. It was changed with `build.sh` and has not been run since.

What the page shows:

1. **A JSON document** from the page's own origin, with a blocking request, and a value from it.
2. **A binary download**: 8 MiB of octets into a Lisp vector, with the time it took. Lisp checks a sample of them against the pattern the server sends.
3. **A streamed response**, a line every 0.7 s. The operation returns at once; each chunk is a later message, and `body-pipe-on-data` shows it. **Cancel** ends the connection, and the reader gets `http-canceled`.
4. **A server that does not allow this page**: `http-connection-error`. The browser tells a script only that the request failed, and the message says so.
5. **A header the browser keeps to itself**: `unsupported-operation`, and nothing is sent.

| Measured in headless Chrome 160, macOS arm64 | |
|---|---|
| One small request, page to Lisp to server and back (median of 50) | 1.3 ms |
| The same `fetch` from the page, without Lisp | 0.2 ms |
| 8 MiB of octets into a Lisp vector (median of 7) | 7 ms |
| The same `fetch` from the page, without Lisp | 3.3 ms |
| Added to the world by HTTP, brotli | 309 kB (794 kB without, 1103 kB with `http-protocol` and `http-backend-fetch`), and 2 kB for `http-fetch.js` |
| Download, first visit, brotli | 1.26 MB |

These are the committed run ([`measurements.json`](measurements.json), [`browser-output.txt`](browser-output.txt)); times vary from run to run. Of the 309 kB, most is the telemetry that `http-protocol` records for a request, which a world without telemetry does not need ([http-protocol#139](https://github.com/egao1980/http-protocol/issues/139)). The worlds it compares are the systems `/without`, `/with-protocol` and `/with-backend` in the `.asd`.

## On any Lisp

```bash
cd harness/http-fetch
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require :asdf)' \
  --eval '(asdf:load-system :harness-demos-http-fetch)' \
  --eval '(uiop:quit (if (harness-demos-http-fetch:run-demos) 0 1))'
```

On Windows with Roswell, put `ros +Q run` in place of `sbcl`. `run-demos` returns NIL if any check fails. The run shows the same five steps, and in the last one also `:proxy`, `:max-redirects`, `:cookies` and `:want-stream` refused, and the restart `continue`, which sends the request without the option. A sixth step shows the cache mode of a request and of a backend, as it reaches the browser, and the refusal of a mode that does not exist; [`web-worker-pwa/`](../web-worker-pwa/) shows what a mode does.

## Notes

- A blocking request stops the worker until the response is there. `send-async` does not.
- Bodies cross the bridge as octets, straight from and to the VM's memory, because [`web/worker.js`](web/worker.js) makes the VM with `jsBridge.vmOptions`. Before http-backend-fetch 0.2.0 they were text or base64, and 8 MiB took about ten seconds.
