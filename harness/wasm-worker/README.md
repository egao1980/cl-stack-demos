# wasm-worker: Common Lisp in a web worker

A page with no server behind it. Each call from the page is a message to a web worker, and the worker runs a Common Lisp image in WebAssembly: [Miser](https://github.com/coalton-lang/miser) (the `egao1980/miser` fork), interpreter only, with a saved world. The page is a small PWA: a manifest and a service worker, so it starts with no network.

This is the hello-world of the feasibility study [cl-stack#1473](https://github.com/egao1980/cl-stack/issues/1473). The answers and the recommendation are in [wasm-pwa.md](https://github.com/egao1980/cl-stack/blob/main/docs/capabilities/wasm-pwa.md). It is a study, not a library: the bridge an application would use is [cl-stack#1478](https://github.com/egao1980/cl-stack/issues/1478).

[Video of the page answering calls](hello.mp4) (16 s).

## What it shows

| Step | Where |
|---|---|
| Ten stack libraries load through ASDF **on the wasm VM** (`json-protocol`, `json-backend-jzon`, `log-protocol`, `html-protocol`, `toml-protocol`, `cl-stack-pathlib`, `datetime-protocol`, `event-protocol`, `policy-protocol`, `http-protocol`) | `harness-demos-wasm-worker/libraries` in the `.asd` |
| What the operating-system side does there: time, files (in memory), locks; no threads, no programs | `libs/probe.lisp` |
| A `ui-protocol` run and both ends of `ui-wire` work there, stepped by hand: the exchange of ui-wire's README | `libs/probe-ui.lisp` |
| A world answers the page from a worker: a Lisp form in, the printed value or the condition out | `hello/app.lisp`, world `app.mir` |
| The same as an application would: JSON in and out through `json-protocol`, a fixed table of operations, the world stripped | `hello/app-json.lisp`, world `app-json.mir` |
| The failure path: `(car 1)` answers with the `TYPE-ERROR`; malformed JSON answers with `JSON-SYNTAX-ERROR` and its position; the worker goes on | `demo-output.txt`, browser sections |
| The world stays loaded: the call counter goes up, a call costs under a millisecond | the same |
| Lisp calls JavaScript: `(page-url)` asks the worker for the page's URL, which Lisp cannot know | `hello/app.lisp`, `hello/worker.js` |
| Reload from the service worker's cache, and again with the server stopped | `warm` and `offline` lines |

Measured sizes, start-up times and memory are in `demo-output.txt` and `measurements/*.json`; the note quotes them.

## How it is put together

- [`harness-demos-wasm-worker.asd`](harness-demos-wasm-worker.asd): a system for each world, with what [`cl-repo bundle --target emscripten/wasm32`](https://github.com/egao1980/cl-repository/blob/main/docs/reference.md#build-for-another-platform) needs to know: the functions JavaScript names and the stripping level. It loads the system on the wasm VM under Node, so read-time features are the target's (`:wasm32 :emscripten :unix`), and saves the world next to the VM for a web worker.
- `bundle.sh`: what the `build.sh` of this demo and its neighbours share.
- `libs/probes.lisp` runs on that VM before a world is saved.
- `docker/`: for Windows, the toolchain image (Emscripten 4.0.20, the version Miser's CI uses; SBCL as Miser's bootstrap host), the build of Miser, and the step that replaces `cl-repo bundle` there. The neighbours use it too.
- The VM for a web worker is Miser's own `make wasm-worker` (the fork's manual, "Running in a web worker"). `miser.boot(bytes)` loads a world once, `miser.call('wasm-hello:serve', text)` calls a Lisp function by name, string in and string out, and `(miser-sys:host-call "page.url" "")` calls the JavaScript function of that name in `hostFunctions`.
- `hello/worker.js`, `index.html`, `sw.js`, `manifest.webmanifest`: the page, and the worker that passes each message to `miser.call`.
- `hello/serve.js`, `hello/measure.js`: a static server on 127.0.0.1 and the driver that runs the page in a headless browser over the DevTools protocol, measures it and takes the frames of the video.

## Run it

On macOS or Linux, with `cl-repo` 0.59.0, Node 22, `brotli`, Chrome and a checkout of `egao1980/miser` that is built at the commit in `build.ps1` (`make release`, and `make wasm wasm-worker` with Emscripten 4.0.20):

```sh
MISER=/path/to/miser ./build.sh                 # VIDEO=1 makes the video too, with ffmpeg
```

On Windows, with Docker, `cl-repo`, Node 20 or later, and Edge or Chrome, nothing else is installed:

```powershell
pwsh build.ps1 -Miser D:\path\to\miser
```

`bundle --target` fails on Windows ([cl-repository#672](https://github.com/egao1980/cl-repository/issues/672)), so there `cl-repo` only exports the sources and the container builds the worlds. That script was changed with `build.sh` and has not been run since.

Both need Miser's port of ASDF, `build/libraries/miser-asdf/asdf.lisp`: run `sbcl --script tools/libraries.lisp` once in the checkout.

They write `demo-output.txt` and `measurements/`, on Windows `demo-output-windows.txt` and `measurements-windows/`. To open the page yourself afterwards:

```powershell
node hello/serve.js work/out/site 8473          # http://127.0.0.1:8473/ and /?world=app-json.mir
```

## Found

- **cl-repo**: a world that is saved unstripped names directories of the build machine ([cl-repository#667](https://github.com/egao1980/cl-repository/issues/667)). The worlds with the compiler are saved at level 1, which drops source locations, and the build fails if a site names the machine.
- **Service workers**: a worker script answered from a service worker's cache has the URL of the cached response, without its query. The world's name therefore travels in the first message, not in the worker's URL.
- **Environment**: under Emscripten `getenv` sees a fixed environment (`HOME=/home/web_user`), not the host's.
