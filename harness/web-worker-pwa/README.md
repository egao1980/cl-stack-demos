# web-worker-pwa demo: an installable application that starts with no server

`harness-demos-web-worker-pwa` is the closing demo of the WASM / PWA first slice ([cl-stack#1510](https://github.com/egao1980/cl-stack/issues/1510)): a departures board whose program, user interface included, is a Common Lisp image (Miser in WebAssembly) in a web worker. It uses the published pieces together:

| Piece | Here it |
|---|---|
| `cl-stack-web-worker` 0.5.1, `js-bridge-backend-miser` 0.3.0 | starts the application and picks the backends |
| `http-protocol` on `http-backend-fetch` 0.3.0 | fetches the board from the page's own origin |
| `web-worker-storage` 0.1.1 | keeps it in a file, `/board/departures.json` |
| `ui-protocol` 0.29.1, `ui-wire` 0.16.0 | are the program (model, update, view) and its wire to the page |
| a manifest and a service worker, in [`web/`](web/) | make it installable and let it start offline |

[Video](departures.mp4) (15 s): a first visit, a refresh, a reload, the browser started again with the server stopped, a refresh that fails, the server back. Output: [`demo-output.txt`](demo-output.txt).

## Run it

On macOS or Linux, on a built checkout of Miser ([`../wasm-worker/bundle.sh`](../wasm-worker/bundle.sh) says what it needs):

```sh
cd harness/web-worker-pwa
MISER=<checkout of egao1980/miser> ./build.sh      # VIDEO=1 makes the video too
node web/serve.js work/out/site 8495
```

Then open <http://127.0.0.1:8495/>. The page has to come over HTTP, and says so when it is opened as a file.

1. **First visit.** Nothing is stored, so the program asks the server. The server numbers its answers: this is edition 1.
2. **Reload.** The stored board is there, and nothing was requested. **Refresh** gets the next edition.
3. **Stop the server** (Ctrl+C), close the browser, and open the address again. The application starts and shows the stored board. **Refresh** now shows Lisp's condition below the board: `HTTP-CONNECTION-ERROR`.
4. **Start the server again.** Refresh works.

It is also on the blog, made for a host that only serves files: <https://egao1980.github.io/cl-blog/wasm-pwa/> ([below](#on-a-static-host)).

The browser offers to install it (in Edge, the icon in the address bar).

[`cl-repo bundle --target emscripten/wasm32`](https://github.com/egao1980/cl-repository/blob/main/docs/reference.md#build-for-another-platform) loads the application on the WebAssembly VM and saves its world; the `.asd` says which functions JavaScript calls and which file copies the JavaScript of the loaded systems ([`web/js-modules.lisp`](web/js-modules.lisp)). `build.sh` puts the page beside it ([`web/build-site.sh`](web/build-site.sh)), then goes through the steps above in a headless browser with a new profile ([`web/measure.js`](web/measure.js)).

On Windows, `pwsh build.ps1 -Miser <checkout>` does it with Docker, `cl-repo`, Node 20 or later, and Edge or Chrome, in the toolchain container of the neighbour [`wasm-worker/`](../wasm-worker/). `bundle --target` fails there ([cl-repository#672](https://github.com/egao1980/cl-repository/issues/672)), so `cl-repo` only exports the sources and the container builds the world. It writes `demo-output-windows.txt` and `measurements-windows.json`. It was changed with `build.sh` and has not been run since.

## The application

[`src/board.lisp`](src/board.lisp) is a `ui-protocol` program and names no browser. With a stored board it starts from the file and asks nobody:

```lisp
(defmethod ui:ui-init ((program board))
  (let ((stored (stored-board)))
    (if stored
        (list :board stored :origin :stored)
        (values '(:asking t) (ui:effect #'request-board)))))
```

`request-board` calls `http-protocol:send-async`, so the worker is free while the server answers. The answer is a later message to the program. A document is stored only after it was read as JSON; a failed request changes nothing but the condition on the page.

[`src/run.lisp`](src/run.lisp) connects the program to the page. There is no thread: each message from JavaScript is one turn of the run, and a `ui-wire` post channel sends the page what changed.

**The view is ui-wire, not DOM code of this demo.** `wire-view.js` and `dom-view.js` come from the `ui-wire` package; the page only starts the worker and passes messages. It fitted with no change. It has a price: the world is 1.8 MB (brotli), where that of [`web-worker-storage`](../web-worker-storage/), with a view in plain DOM, is 1.0 MB, and the first answer takes more than twice as long. An application with one list and a button does not need it; one with a real interface does not want to write that by hand.

**Bodies cross as octets.** [`web/worker.js`](web/worker.js) makes the VM with `jsBridge.vmOptions`, so the document goes from the browser into a Lisp vector through the VM's memory, not as base64. The run checks it: Lisp says `native` (`bridge-octets-p`), and the octets Lisp took from the memory during a refresh are the length of the document. At 320 octets it makes no difference to the times; [`http-fetch/`](../http-fetch/) shows it with 8 MiB.

## Refresh and the browser's cache

The server allows the browser to keep the board for ten minutes (`Cache-Control: max-age=600`), as GitHub Pages does for every file. In the browser's default cache mode Refresh would then show the kept answer again, and with the server stopped too: a 200 and no condition. So the request says that it wants the server ([http-backend-fetch, The browser's cache](https://github.com/egao1980/http-backend-fetch#the-browsers-cache)):

```lisp
(hp:make-http-request :method :get :url (config:get-string config:*config* "board.url")
                      :extras '(:cache :no-cache))
```

The run checks both: with the server stopped Refresh ends in `HTTP-CONNECTION-ERROR`, and a plain `fetch` of the same address from the page still answers 200 with the last edition.

## The service worker

[`web/sw.js`](web/sw.js) keeps the application's own files, and nothing else:

| Cached | Not cached |
|---|---|
| the page, `worker.js`, the VM (`miser-worker.js`, `.wasm`), the world (`app.mir`), `app.toml`, the JavaScript files of the Lisp systems and of ui-wire, the manifest, the icons | `api/departures.json`. The service worker leaves that request to the browser. The stored board is a file of the application, and with no server Lisp gets the condition instead of an old answer that looks new |

It is registered when the application has drawn itself, so its downloads do not slow the first start. It asks for each file with [`no-cache`](https://developer.mozilla.org/en-US/docs/Web/API/Request/cache), and a server that sends an `ETag` does not send a file again that the page just loaded. If one file cannot be fetched, [nothing is installed](https://developer.mozilla.org/en-US/docs/Web/API/Cache/addAll), and the application goes on needing the server.

**Updates.** The cache is named after a hash of the files. A new build is therefore another `sw.js`, which the browser finds on the next visit with a connection. It fills a cache of its own next to the old one, and the page says that a new version is ready. The new version starts [when no page of the old one is open](https://developer.mozilla.org/en-US/docs/Web/API/Service_Worker_API/Using_Service_Workers); a reload is not enough. The old cache is deleted then. Page, VM and world always come from one build. The stored board is not touched.

**What a deployment needs**

- **HTTPS.** Service workers and [installing](https://developer.mozilla.org/en-US/docs/Web/Progressive_web_apps/Guides/Making_PWAs_installable) need it; `localhost` and `127.0.0.1` are excepted.
- Compression for `app.mir`: a host that does not know the type sends 11 MB instead of 1.8.
- A document at `api/departures.json`, next to the page. It can be a file. All addresses are relative, so the application can be in any directory. The request for it has the cache mode `:no-cache` ([below](#refresh-and-the-browsers-cache)).
- No `id` in the manifest. It is [resolved against the origin](https://www.w3.org/TR/appmanifest/#id-member), so `"./"` names the root of the host; without it the application is known by its `start_url`.

The browser can delete the cache and the stored files when the disk is full ([when](https://developer.mozilla.org/en-US/docs/Web/API/Storage_API/Storage_quotas_and_eviction_criteria)); this demo does not ask for `navigator.storage.persist()`.

## On a static host

```sh
node web/static-host.js work/out/site <a static directory>/wasm-pwa     # build.ps1 -Publish <a static directory> does it too
node web/check-traces.js <a static directory>/wasm-pwa
node --experimental-websocket web/check-static.js <built site> wasm-pwa/ <other pages>
node --experimental-websocket web/check-update.js <old static directory> <new one> wasm-pwa/
```

[`web/static-host.js`](web/static-host.js) copies the built site for a host like GitHub Pages. The world is packed as `app.mir.gz` and unpacked in the worker, because such a host sends a type it does not know uncompressed. `api/departures.json` is a file, so it is always edition 1, and the page says that. The service worker's list and build id are made again. [`web/check-traces.js`](web/check-traces.js) fails if a file names the build machine, its user or its directories; it looks into the packed world too.

[`web/check-static.js`](web/check-static.js) takes a directory, which it serves below a path with GitHub Pages' headers, or the `https` address of the published site. It checks the first visit, a reload, that the service worker controls none of the other pages, and a start with no connection, with the condition after Refresh. [`web/check-update.js`](web/check-update.js) serves an old and a new copy one after the other at the same address: the visitor is told, the new one starts after the last tab was closed, and the stored board is still there.

## Measured
Headless Chrome 160 on macOS arm64, server on the same machine, medians of 9, from the committed run ([`measurements.json`](measurements.json)). They vary from run to run and by machine: headless Edge 159 on the Windows x64 workstation took 291, 316 and 307 ms to the first answer.

| | First answer of Lisp | The board is on the page |
|---|---|---|
| First visit | 156 ms | 173 ms, with the request |
| Reload, from the service worker's cache | 144 ms | 144 ms, from the file |
| Server stopped | 142 ms | 142 ms, from the file |

The first visit downloads 2.01 MB (brotli). On a real connection its time is that of the download; the other two rows do not depend on it. The WebAssembly memory is 33.2 MiB.

## Limits

- With about 4 GB of free disk or less, Chrome on macOS did not put the 11.7 MB world into the service worker's cache, so the page does not start offline there, and does not say so ([cl-stack-demos#762](https://github.com/egao1980/cl-stack-demos/issues/762)).
- Tested in Edge and Chrome, not in Firefox or Safari, and installing was not done: the run asks the browser what speaks against it, and the answer is nothing.
- One tab at a time has the storage. A second one fetches its board on every start, does not keep it, and says so ([`web-worker-storage`](../web-worker-storage/)).
- The packaging is by hand. [`pwa-packaging`](../pwa-packaging/) has the same program packaged by `app-package-backend-pwa` from a description.
