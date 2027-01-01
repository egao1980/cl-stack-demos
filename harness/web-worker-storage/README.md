# web-worker-storage demo: notes that survive a reload

`harness-demos-web-worker-storage` shows **web-worker-storage 0.1.1** and **cl-stack-web-worker 0.4.2** ([cl-stack#1480](https://github.com/egao1980/cl-stack/issues/1480)) from GHCR. A small notes application runs as a Common Lisp image (Miser in WebAssembly) in a web worker and keeps its notes in a file. Reload the page or restart the browser, and they are there. No server has them.

[Video](notes.mp4) (14 s): two notes, a reload, a third note, the page in another tab, "Forget everything", a reload. Output: [`demo-output.txt`](demo-output.txt).

## Run it

```powershell
cd harness/web-worker-storage
pwsh build.ps1 -Miser <checkout of egao1980/miser>      # two minutes, once
node ../wasm-worker/hello/serve.js work/out/site 8481
```

Then open <http://127.0.0.1:8481/>. The page has to come over HTTP, and says so when it is opened as a file.

- **Reload.** The notes stay; the line below them shows when the page started.
- **Open a second tab.** One worker at a time has the storage. The second tab says that its notes are not kept, and works in memory. Close the first tab and reload the second: it has the notes.
- **`?kind=idbfs`** keeps the notes in IndexedDB, as in a browser without an origin private file system (OPFS).

`build.ps1` needs Docker, `cl-repo`, Node 20 or later, Edge or Chrome, and `ffmpeg`. It uses the toolchain container and the server of the neighbour [`wasm-worker/`](../wasm-worker/), builds the VM from a pinned commit of Miser, loads the application on it and saves the world ([`web/build-site.sh`](web/build-site.sh)), then uses the page in a headless browser and makes the video ([`web/measure.js`](web/measure.js)).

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

[`web/worker.js`](web/worker.js) prepares the storage before Lisp starts: `webWorkerStorage.prepare()`, then `webWorkerStorage.attach(miser.FS)`. Its `jsBridge.attach` is another matter: with it octets cross the bridge through the VM's memory and not as base64. The notes do not use that, their files are in the VM already; the run checks that Lisp finds it (`bridge-octets-p`).

## Measured

Headless Edge 159 on Windows x64, medians, from the committed run ([`measurements.json`](measurements.json)); they vary from run to run.

| | OPFS | IndexedDB |
|---|---|---|
| `(flush)` after writing 100 bytes | 2 ms | 0.6 ms |
| `(flush)` after writing 1 MB | 7.3 ms | 0.4 ms |
| Open and read the store at the start: empty | 15.3 ms | 1.7 ms |
| with 1 MB of files | 23 ms | 4.3 ms |
| with 11 MB of files | 45.4 ms | 26.5 ms |
| First answer after the page started: empty store | 121.7 ms | 123.8 ms |
| with 11 MB of files | 146.5 ms | 128.7 ms |

The first visit downloads 1.1 MB (brotli).

On IndexedDB `flush` returns before the notes are on the disk (`:pending`), so its time is only that of starting it.
