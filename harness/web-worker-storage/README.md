# web-worker-storage demo: notes that survive a reload

`harness-demos-web-worker-storage` shows **web-worker-storage 0.1.1** and **cl-stack-web-worker 0.5.1** ([cl-stack#1480](https://github.com/egao1980/cl-stack/issues/1480)) from GHCR. A small notes application runs as a Common Lisp image (Miser in WebAssembly) in a web worker and keeps its notes in a file. Reload the page or restart the browser, and they are there. No server has them.

[Video](notes.mp4) (14 s): two notes, a reload, a third note, the page in another tab, "Forget everything", a reload. Output: [`demo-output.txt`](demo-output.txt).

## Run it

On macOS or Linux, on a built checkout of Miser ([`../wasm-worker/bundle.sh`](../wasm-worker/bundle.sh) says what it needs):

```sh
cd harness/web-worker-storage
MISER=<checkout of egao1980/miser> ./build.sh      # VIDEO=1 makes the video too
node ../wasm-worker/hello/serve.js work/out/site 8481
```

Then open <http://127.0.0.1:8481/>. The page has to come over HTTP, and says so when it is opened as a file.

- **Reload.** The notes stay; the line below them shows when the page started.
- **Open a second tab.** One worker at a time has the storage. The second tab says that its notes are not kept, and works in memory. Close the first tab and reload the second: it has the notes.
- **`?kind=idbfs`** keeps the notes in IndexedDB, as in a browser without an origin private file system (OPFS).

[`cl-repo bundle --target emscripten/wasm32`](https://github.com/egao1980/cl-repository/blob/main/docs/reference.md#build-for-another-platform) loads the application on the WebAssembly VM and saves its world; the `.asd` says which functions JavaScript calls and which file copies the JavaScript of the loaded systems ([`web/js-modules.lisp`](web/js-modules.lisp)). `build.sh` puts the page beside it ([`web/build-site.sh`](web/build-site.sh)) and uses the page in a headless browser ([`web/measure.js`](web/measure.js)).

On Windows, `pwsh build.ps1 -Miser <checkout>` does it with Docker, `cl-repo`, Node 20 or later, and Edge or Chrome, in the toolchain container of the neighbour [`wasm-worker/`](../wasm-worker/). `bundle --target` fails there ([cl-repository#672](https://github.com/egao1980/cl-repository/issues/672)), so `cl-repo` only exports the sources and the container builds the world. It writes `demo-output-windows.txt` and `measurements-windows.json`. It was changed with `build.sh` and has not been run since.

## The application

[`src/notes.lisp`](src/notes.lisp) names no browser. A note is a line appended with `with-open-file`; `cl-stack-pathlib` reads them.

```lisp
(worker:start-app config-file :storage t)   ; mounts what app.toml says: /notes
...
(with-open-file (out (below-mount "notes.txt") :direction :output :if-exists :append
                                               :if-does-not-exist :create)
  (write-line text out))
(storage:flush)                             ; :stored when it is on the disk
```

What can go wrong is a `storage-error` with restarts. The application takes `continue` and shows the condition's text on the page: with a second tab (`storage-in-use`) the files are in memory, with a full quota (`storage-full`) the last change is not saved.

[`web/worker.js`](web/worker.js) prepares the storage before Lisp starts: `webWorkerStorage.prepare()`, then `webWorkerStorage.attach(miser.FS)`. Its `jsBridge.vmOptions` is another matter: with it octets cross the bridge through the VM's memory and not as base64. The notes do not use that, their files are in the VM already; the run checks that Lisp finds it (`bridge-octets-p`).

## Measured

Headless Chrome 160 on macOS arm64, medians, from the committed run ([`measurements.json`](measurements.json)); they vary from run to run.

| | OPFS | IndexedDB |
|---|---|---|
| `(flush)` after writing 100 bytes | 0.7 ms | 0.3 ms |
| `(flush)` after writing 1 MB | 5.1 ms | 0.2 ms |
| Open and read the store at the start: empty | 3.5 ms | 1 ms |
| with 1 MB of files | 10 ms | 2.8 ms |
| with 11 MB of files | 29.6 ms | 9.6 ms |
| First answer after the page started: empty store | 47.2 ms | 46.5 ms |
| with 11 MB of files | 68.6 ms | 49.4 ms |

The first visit downloads 1.1 MB (brotli).

On IndexedDB `flush` returns before the notes are on the disk (`:pending`), so its time is only that of starting it.
