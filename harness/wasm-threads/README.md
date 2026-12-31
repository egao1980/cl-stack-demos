# wasm-threads: threads, fibers and several images for Lisp in WebAssembly

The measured experiments of the research issue [cl-stack#1499](https://github.com/egao1980/cl-stack/issues/1499): how threads and processes can work for a Lisp image in WebAssembly in a browser. The answers and the recommendation are in [wasm-threads.md](https://github.com/egao1980/cl-stack/blob/main/docs/capabilities/wasm-threads.md). It follows [`wasm-worker/`](../wasm-worker/) and uses the same Lisp, [Miser](https://github.com/coalton-lang/miser) (the `egao1980/miser` fork at `b4d2ae8`), and the same worker entry shim. It is a study, not a library: nothing here is an API, and nothing in Miser was changed.

## What it shows

| Step | Where |
|---|---|
| Miser's fibers run on the stock, single-threaded wasm VM: a generator, three tasks that make blocking-style calls interleaved on one thread, the condition for a dead fiber, switch and creation cost | `probes/fibers.lisp`, `demo-output.txt` |
| The stock wasm VM has no threads: `make-thread` signals | `probes/threads.lisp`, first run |
| The same VM sources link with Emscripten pthreads once one warning is silenced, and Miser's native threads then work under Node: four threads, atomics, a mutex, semaphores, allocation in every thread, real parallel speed-up | `docker/build-miser.sh`, `probes/threads.lisp`, second run |
| Two images in two web workers: start cost of the first and the second, WebAssembly memory of each, round trips page to image and image to image over a `MessageChannel` | `two/`, `measurements.json` |
| A call that needs the other image, as a future resolved by a later message, and the same written as straight-line code on a fiber that stays parked between runs of the image | `two/app.lisp` (`split-sum`, `blocking-style-sum`) |
| The failure path: the peer's `TYPE-ERROR` comes back as an error in the asking image, and both images go on | `peerError`, `afterError` in `measurements.json` |
| The pthreads VM in the browser: it does not start from a plain static server (no `SharedArrayBuffer`), and runs four threads in one image when the server sends the two isolation headers | the three runs in `measurements.json` |

## Numbers (headless Edge 159, Windows workstation, 127.0.0.1)

| Measure | Stock VM, plain server | pthreads VM, COOP + COEP |
|---|---:|---:|
| First image ready, from the page | 93 ms | 78 ms |
| Second image ready, started after the first | 48 ms | 49 ms |
| Four more images started together, all ready | 69 ms | 95 ms |
| WebAssembly memory, each image | 66.4 MiB | 66.4 MiB |
| Round trip page to worker, no Lisp | under 0.1 ms | 0.03 ms |
| Round trip page to image, `(+ 1 2)` | 0.4 ms | 0.35 ms |
| Round trip worker to worker, no Lisp | 0.1 ms | 0.03 ms |
| Page to image A to image B and back (three runs of Lisp) | 0.8 ms | 0.73 ms |
| The same in blocking style on a fiber, two waits on the peer (five runs of Lisp) | 1.3 ms | 1.2 ms |
| CPU-bound work twice in one image / once in each of two images | 131 / 64 ms | 116 / 58 ms |
| The same work once in each of six images | 69 ms | 63 ms |
| Four threads in one image / the same work in one thread | signals / 250 ms | 96 / 245 ms |

Without isolation the browser's timer is coarse (0.1 ms steps), so the small figures in the first column are rounded. Under Node on the stock VM: 100,000 fiber switches there and back take 331 ms (3.3 microseconds each); 1,000 fibers are made and parked in about 0.4 s. Under Node on the pthreads VM: 2,000 semaphore round trips between two threads take 105 ms.

Sizes: the pthreads VM is 270,543 bytes of wasm and 117,916 of JavaScript against 255,159 and 98,061 for the stock one (brotli: 107 + 27 KB against 101 + 23 KB).

## How it is put together

- `docker/`: the toolchain image (Emscripten 4.0.20, SBCL as Miser's bootstrap host) and the build of Miser: native, the stock `make wasm`, and `make wasm` with `-pthread`.
- `probes/`: Lisp run under Node on those VMs.
- `two/worker_main.c`: the entry shim of `wasm-worker` (load a world, call its toplevel again), unchanged. `two/build.sh` links it twice, stock and with `-pthread -sPTHREAD_POOL_SIZE=4`.
- `two/app.lisp`: the world both workers load. Lisp cannot call JavaScript and cannot block, so a call that needs the peer ends its run with `ask ID FORM`; `two/worker.js` carries the form over the port and runs Lisp again with the value.
- `two/index.html`: starts the images and measures. `two/measure.js` runs it in a headless browser against three servers and writes `measurements.json`.
- `two/serve.js`: the static server, plain or with the isolation headers.

No `.asd` and no `cl-repo` step: the world holds no stack library.

## Run it

Needs Docker, Node 22 or later, Edge or Chrome, and a checkout of `egao1980/miser` that has commit `b4d2ae8`. Nothing is installed on the machine.

```powershell
pwsh build.ps1 -Miser D:\path\to\miser          # about two minutes
```

It writes `demo-output.txt` and `measurements.json`. To see the page yourself afterwards (it must be served; opened as a file it says so):

```powershell
node two/serve.js work/out/site                 # http://127.0.0.1:8474/  the stock VM, as on a plain static host
node two/serve.js work/out/site --isolate       # http://127.0.0.1:8475/?vm=miser-pthread.js  threads in one image
```

There is no video: the page is a measurement that prints its results as JSON, not a user interface.

## Found

- **Miser, wasm with pthreads**: `make wasm CFLAGS="-O2 -pthread" LDFLAGS="-pthread …"` stops at `-Wpthreads-mem-growth` because the Makefile builds with `-Werror` and `-sALLOW_MEMORY_GROWTH`. With `-Wno-pthreads-mem-growth` it links and the thread probes pass. Filed with the build target it needs: [miser#84](https://github.com/egao1980/miser/issues/84).
- **The pthreads VM on a page that is not cross-origin isolated** does not fail with a condition: the module never becomes ready. The page reports it after ten seconds. A loader has to check `crossOriginIsolated` first and pick the stock VM.
- **An unhandled error in a Miser thread** ends the whole process under Node (the first version of the thread probe did that); in a worker that would take the image down.
