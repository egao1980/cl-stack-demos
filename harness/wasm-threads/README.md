# wasm-threads: threads, fibers and several images for Lisp in WebAssembly

Threads for a Lisp image in a web worker, built and measured: [Miser](https://github.com/coalton-lang/miser)'s VM with threads, which `make wasm-worker-threads` builds in the [`egao1980/miser`](https://github.com/egao1980/miser) fork, with our concurrency libraries' test suites running on it. Beside it, the two other ways from the research issue [cl-stack#1499](https://github.com/egao1980/cl-stack/issues/1499): fibers in one image, and several images that send each other messages. The conclusions are in [wasm-threads.md](https://github.com/egao1980/cl-stack/blob/main/docs/capabilities/wasm-threads.md).

## What it shows

| Step | Where |
|---|---|
| Threads under Node: atomics, a mutex, semaphores, allocation in every thread, an error handled in a thread. The VM without threads signals in `make-thread` | `probes/threads.lisp`, `built/probe.js` |
| The suites of `concurrency-protocol` and `cl-stack-executors`, under Node and in the browser | `built/suites.lisp`, `built/suites.js` |
| A page from a plain server: the VM with threads says at once which two headers are missing, and the page goes on with the VM without threads | `built/page.js`, "plain server" in `built-measurements.json` |
| A page from a server that isolates it: how many threads at once, 100 in turn within one call, an unhandled error, a call of JavaScript from a thread, which browser functions refuse the shared memory | the same, "server that isolates the page" |
| Start time and memory, and the same work on 1, 2, 4 and 8 threads | the same |
| Ten minutes of mixed work in four threads, with the memory watched | the same, "mixed work in four threads" |
| Octets that JavaScript changes in place in the shared memory, while four threads collect | `built/octets.lisp`, `built/octets.js` |
| The fiber kernel of `concurrency-protocol` on the VM without threads: a thread pool, promises that JavaScript settles later, a thread that computes in slices, and what fails, all driven by `run-scheduler` and `setTimeout` | `fibers/`, `fibers/demo-output.txt` |
| Fibers on one thread: a generator, three interleaved tasks, the condition for a dead fiber, the cost of a switch | `probes/fibers.lisp` |
| Two images in two web workers: start, memory, round trips over a `MessageChannel`, a future resolved by a later message, the same on a fiber that stays parked between calls, the peer's error | `two/`, `measurements.json` |

## Numbers

Headless Chrome 160 on an Apple silicon Mac with 10 cores, served from 127.0.0.1. Miser `68c2d43`, the committed run of `build.sh`. The run of the demo's first version on the Windows workstation (headless Edge 159, 32 hardware threads, Miser `ef29d48`) is kept in `demo-output-windows.txt`, `built-measurements-windows.json` and `measurements-windows.json`.

| Measure | VM without threads | VM with threads |
|---|---:|---:|
| Download, `.wasm` + `.js`, raw | 253,687 + 99,436 | 269,861 + 120,593 |
| The same, brotli | 99,455 + 23,831 | 106,378 + 27,822 |
| Image ready, from the page (median of 5) | 21 ms | 27 / 19 / 59 / 62 ms with 0 / 4 / 8 / 16 threads ready |
| WebAssembly memory at the start | 23.8 MiB | 23.8 MiB; about 15 MiB more for each thread at once, reused by later ones (measured apart from this run, [wasm-threads.md](https://github.com/egao1980/cl-stack/blob/main/docs/capabilities/wasm-threads.md)) |

The same work, median of 5, in milliseconds:

| Work | VM without threads | With threads, none made | 1 thread | 2 | 4 | 8 |
|---|---:|---:|---:|---:|---:|---:|
| Arithmetic that allocates nothing | 1310 | 1282 | 1286 | 645 | 366 | 261 |
| Lists, 960,000 of 100 conses | 1469 | 1483 | 1482 | 810 | 491 | 570 |

So four threads are 3.5 times as fast as one at arithmetic and 3.0 times at allocation, where each collection stops them all; eight are slower than four there. Code that makes no thread pays -2% and 1% for the threaded build in this run.

| Long run, 10 minutes, 4 threads | |
|---|---:|
| Rounds of arithmetic, allocation, a shared table under a mutex, calls of JavaScript, threads within threads | 1,335,891, no error |
| Memory | 917.2 MiB from 10 s to the end (the table alone holds 125 MiB) |
| Slowest of the 13 answers to a call from the page meanwhile | 96 ms |

| Suite, tests passed | Node 26 | Chrome, 16 threads ready |
|---|---:|---:|
| `concurrency-protocol/conformance` | 98 of 98 | 98 of 98 |
| `concurrency-protocol/tests` | 31 of 31 | 31 of 31 |
| `cl-stack-executors/tests` | 65 of 65 | 65 of 65 |
| `cl-stack-executors/promises/tests` | 4 of 4 | 4 of 4 |

`concurrency-protocol` (0.5.0) runs on its own Miser backend there, on `miser-thread`.

Two images, without threads and with them: the second image is ready in 20 and 19 ms, a round trip page to image takes 0.1 ms, page to image to image and back 0.2 ms on both. Under Node, 100,000 fiber switches there and back take 206 ms.

In the probe under Node one thread takes 208 ms for what four do in 59 ms.

Threads that start as soon as the image is ready, before and after the fix of miser#94 (`slowStart` in `built/page.js`; one run each):

| Rounds of mixed work in 15 s, four threads | Started at once | After a short call and 1.5 s |
|---|---:|---:|
| Windows workstation, Edge: Miser `a7d6b02`, before | 2,168 | 15,249 |
| The same, Miser `ef29d48`, after | 15,337 | 15,596 |
| Apple silicon Mac, headless Chrome 160: Miser `b6f2b6a`, before | 7,525 | 32,964 |
| The same, Miser `ef29d48`, after | 33,480 | 33,636 |
| The same, Miser `68c2d43`, the committed run | 33,670 | 33,280 |

## Run it

On macOS or Linux, on a checkout of `egao1980/miser` at the commit named in `build.ps1`, built with `make release` and, with Emscripten 4.0.20, `make wasm wasm-worker wasm-worker-threads` ([`../wasm-worker/bundle.sh`](../wasm-worker/bundle.sh) says what else it needs):

```sh
MISER=/path/to/miser ./build.sh                # twenty minutes, ten of them the long run
MISER=/path/to/miser MINUTES=0.5 ./build.sh    # a short one
MISER=/path/to/miser fibers/run.sh             # the fiber kernel alone: fibers/demo-output.txt
```

On Windows, with Docker, `cl-repo`, Node 20 or later, and Edge or Chrome:

```powershell
pwsh build.ps1 -Miser D:\path\to\miser [-Minutes 0.5]
```

It also builds the VMs and runs their own tests. [`cl-repo bundle --target`](https://github.com/egao1980/cl-repository/blob/main/docs/reference.md#build-for-another-platform), which `build.sh` uses, fails on Windows ([cl-repository#672](https://github.com/egao1980/cl-repository/issues/672)), so there `cl-repo` only exports the sources and the container builds the worlds. The script was changed with `build.sh` and has not been run since.

They write `demo-output.txt`, `built-measurements.json` and `measurements.json`, on Windows with `-windows` in the names. To see the pages yourself afterwards (they must be served; opened as a file they do not work):

```powershell
node two/serve.js work/out/built                # http://127.0.0.1:8474/  a plain static host: the error, then the VM without threads
node two/serve.js work/out/built --isolate      # http://127.0.0.1:8475/  threads in one image
node two/serve.js work/out/two                  # two images in two workers
```

There is no video: the pages print their results as JSON and have no user interface.

## How it is put together

- [`harness-demos-wasm-threads.asd`](harness-demos-wasm-threads.asd): a system for each world. `cl-repo` loads it on the wasm VM without threads and saves the world; the VM with threads runs the same worlds.
- `docker/`: for Windows, the toolchain image (Emscripten 4.0.20, SBCL as Miser's bootstrap host) and the build of Miser with its tests.
- `built/`: the world of the page (`work.lisp`), the world of the suites (`suites.lisp`), the page, its worker, and `measure.js`, which drives a headless browser. `build.sh` runs the probes and suites under Node and makes the sites.
- `fibers/`: an application of threads, futures and promises (`app.lisp`), and its host (`host.js`), which calls Lisp once for each message and sets a timer for what `run-scheduler` answers.
- `two/`: the two images. A call that needs the peer returns `ask ID FORM`; `worker.js` carries the form over the port and calls Lisp again with the value. `serve.js` is the static server, plain or with the isolation headers.
- `browser.js`: a headless browser with a fresh profile, over its DevTools port.

## Found

- **A thread that started right after the image was ready ran 4 to 8 times slower than one that started later**, for as long as it ran, because V8 left it in the code of its first, quick compilation. Fixed in Miser `ef29d48` ([miser#94](https://github.com/egao1980/miser/issues/94)): no warm-up is needed any more.
- **`atomic-protocol` takes a lock per cell on Miser**, so an interrupt that uses the cell its target is reading fails. That was one failure in 15 runs of the conformance suite: [atomic-protocol#9](https://github.com/egao1980/atomic-protocol/issues/9).
- **A browser has only the threads that were started with the VM**: 8, or as many as the option `threads` of `createMiser` says. One more signals an error. `concurrency-protocol`'s conformance suite needs more than 8 and `cl-stack-executors`' one case with twelve, so the page starts 16 for them. Node.js has no such limit.
- **A view of the shared memory is refused** by `TextDecoder`, `Blob`, `WebSocket.send` and others; a copy (`slice`) works. The rule for the bridge: [js-bridge-protocol#4](https://github.com/egao1980/js-bridge-protocol/issues/4#issuecomment-8267819255).
