# web-worker-canvas demo: a chart that Lisp draws in the browser

`harness-demos-web-worker-canvas` is the demo of [`canvas-backend-html`](https://github.com/egao1980/canvas-backend-html) 0.2.0 ([cl-stack#1513](https://github.com/egao1980/cl-stack/issues/1513)): a Common Lisp image (Miser in WebAssembly) in a web worker builds a chart with `canvas-protocol` and draws it on a canvas of the page. The page passes a size and nothing else.

| Piece | Here it |
|---|---|
| `cl-stack-web-worker` 0.4.2, `js-bridge-backend-miser` 0.2.0 | starts the application and carries the calls |
| `canvas-protocol` 0.22.0 | builds the chart as a draw list, and judges the conformance pictures |
| `canvas-backend-html` 0.2.0 | sends the draw list as one batch, draws it on the `OffscreenCanvas`, measures text with the browser, carries pixels as octets |

[Video](chart.mp4) (14 s): the chart, more points, the canvas resized, pixel ratio 2, the dark scheme, animation. Output: [`demo-output.txt`](demo-output.txt) from macOS, [`demo-output-windows.txt`](demo-output-windows.txt) from Windows.

## Run it

```powershell
cd harness/web-worker-canvas
pwsh build.ps1 -Miser <checkout of egao1980/miser>      # about 13 minutes
node web/serve.js work/out/site 8496
```

Then open <http://127.0.0.1:8496/>. The page has to come over HTTP, and says so when it is opened as a file. <http://127.0.0.1:8496/tests.html> runs the browser tests and shows the pictures they compare.

- **Drag the corner** of the chart: Lisp lays it out again for the new size, it is not stretched.
- **Points** sends a number; Lisp draws a new chart.
- **Animate**: Lisp asks the browser for each frame (`requestAnimationFrame` in the worker) and tells the page when one is drawn.
- Zoom the page, move the window to another screen, or switch the system to dark: the picture follows the pixel ratio and the colour scheme.

`build.ps1` needs Docker, `cl-repo`, Node 20 or later, and Edge or Chrome. `cl-repo` exports the Lisp sources for the browser on Windows; its `bundle --target` cannot load them there yet ([cl-repository#672](https://github.com/egao1980/cl-repository/issues/672)), so the container does that step. The script uses the toolchain container of the neighbour [`wasm-worker/`](../wasm-worker/), builds the VM from a pinned commit of Miser, loads the application on it, saves the world whole and stripped, and **fails if the site names the build machine** (its host name, the user name, a workspace path) ([`web/bundle-in-container.sh`](web/bundle-in-container.sh), [`web/build-site.sh`](web/build-site.sh)). Then it runs the site under Node.js and in a headless browser with a new profile ([`web/measure.js`](web/measure.js)). With `-Video` it makes the video from the browser's frames (`VIDEO=1` for `build.sh`):

```powershell
ffmpeg -y -framerate 8 -i work/out/frames/f%04d.png -vf scale=900:-2 -c:v libx264 -pix_fmt yuv420p -crf 30 -movflags +faststart chart.mp4
```

On macOS or Linux, without Docker, on a built Miser checkout ([`build.sh`](build.sh) says what it needs):

```sh
MISER=<checkout> BROWSER='/Applications/Google Chrome.app/Contents/MacOS/Google Chrome' ./build.sh
```

There `cl-repo` 0.59.0 builds the world in one command, and `build.sh` only adds the page to it ([Build for another platform](https://github.com/egao1980/cl-repository/blob/main/docs/reference.md#build-for-another-platform)):

```sh
cl-repo bundle --target emscripten/wasm32 --miser <checkout> --output <dir>
```

- The dependencies are resolved for Miser in the browser. The `.asd` names the facades only; `js-bridge-backend-miser` and `unicode-backend-cl-unicode` come through their `(:feature …)` dependencies.
- The sources are loaded on the WebAssembly VM under Node.js. `:cl-repo (:bundle …)` in the `.asd` names the functions that `worker.js` calls and [`web/js-modules.lisp`](web/js-modules.lisp), which puts the JavaScript halves of the loaded systems into the bundle.
- A library with natives and no build for the browser is refused. `demo-output.txt` starts with that: a project on `cl-stack-ssl`. The Lisp condition is `target-natives-missing`; its `continue` restart goes on with the Lisp sources.

## The application

[`src/app.lisp`](src/app.lisp) names the facade, canvas-protocol and its backend, and no browser API:

```lisp
(defun draw ()
  (destructuring-bind (&key ((:canvas name)) width height scale &allow-other-keys) *view*
    ...
    (length (canvas:render-draw-list (renderer) (chart-draw-list) name :scale scale))))

(bridge:define-operation "show" (arguments)   ; the page: a size, a pixel ratio, data
  (update-view arguments)
  (draw))
```

The chart's labels are laid out by Lisp with widths the browser measured, so `chart-draw-list` gets the renderer's measurer. Animation is a chain of `request-frame` callbacks; each is a later message, so the worker is never blocked.

The operations `picture`, `image`, `photo` and `read-back` are for the tests: a picture made in Lisp goes to JavaScript as an image, is drawn, and comes back to Lisp, equal. The worker script hands the VM to `jsBridge.attach`, so the octets are copied straight from and to its memory.

The page ([`web/index.html`](web/index.html), [`web/page.js`](web/page.js)) transfers its canvas to the worker and sends `show` when its box, the pixel ratio or the colour scheme changes: one request at a time, and what changed meanwhile goes into the next. [`web/worker.js`](web/worker.js) attaches the canvas for Lisp (`htmlCanvas.attach`).

## Tests

| Level | What | Count |
|---|---|---|
| Node.js on the worker VM ([`web/node-test.js`](web/node-test.js)) | The stripped and the whole world load. canvas-protocol runs on Miser: a chart, bounds, the recording renderer, a frozen page. Lisp's batch crosses the real bridge and `html-canvas.js` reads it. Node.js has no canvas: a context that records its calls stands in, so no pixel and no font is tested here | 11 on each world |
| Headless Edge or Chrome ([`web/tests.html`](web/tests.html), [`web/measure.js`](web/measure.js)) | canvas-protocol's 41 draw conformance cases, drawn by Lisp, read back as pixels and judged by Lisp with the judge's own tolerances. Text widths against the page's `measureText`. Ink of drawn texts against the browser's bounding box. The worker's picture against the page's. An image and a read-back, pixel by pixel. Frames, refusals, a missing font. Then the page as a person uses it | 27 |

The backend's own 28 tests run on SBCL with the loopback bridge, in its repository.

## Measured

Headless Chrome 160 on macOS, Apple silicon, server on the same machine, from the committed run ([`measurements.json`](measurements.json)). Times vary from run to run. The chart has 112 draw operations.

| | |
|---|---|
| First picture after the page started, median of 7 first visits | 120 ms (the world boots in 14 ms, Lisp draws for 77.1 ms) |
| A later picture, median of 30 | 35.2 ms, of which Lisp 35 ms |
| …of that: building the chart's draw list / resolving and encoding / JSON | 19 / 10 / 6 ms |
| JavaScript drawing the batch | 0.051 ms |
| One call of JavaScript from Lisp | 0.09 ms |
| The same batch posted to the page and drawn there | 33.9 ms |
| Animation | 25.9 frames a second |
| The 41 conformance cases | 0.5 s |
| Download of a first visit, brotli | 1.28 MB in 13 files; the world is 1.13 MB |
| WebAssembly memory | 26.0625 MiB |

Headless Edge 159 on Windows x64, with other builds running ([`measurements-windows.json`](measurements-windows.json)): 259 ms to the first picture, of which Lisp 148.3 ms. That run has `cl-stack-web-worker` 0.5.0 and uses 37.8125 MiB ([cl-stack-web-worker#10](https://github.com/egao1980/cl-stack-web-worker/issues/10)).

Pixels, medians of 9. The columns for 0.1.0 and for base64 are runs of the same application on the same machine and day, not the committed run; json-protocol is 0.22.1 in all:

| | canvas-backend-html 0.1.0, JSON numbers | 0.2.0 | 0.2.0 without `jsBridge.attach`, base64 |
|---|---|---|---|
| Lisp reads back 640 × 360 pixels | 2336 ms | 1.2 ms | 678 ms |
| Lisp makes an image of 256 × 256 pixels | 672 ms | 19.8 ms | 253 ms |

Nearly all of the image's time is Lisp packing one list a pixel (18 ms without the JavaScript part, under Node.js). The first version of this demo, in headless Edge 159 on Windows x64, needed 70.3 ms a picture and 307 ms to the first one; that is another machine, browser and Miser.

**Lisp is the frame time.** The canvas and a call of the bridge cost a tenth of a millisecond or less each; the rest is Miser building and encoding the picture. The design notes with the reasons are in [canvas-backend-html.md](https://github.com/egao1980/cl-stack/blob/main/docs/capabilities/canvas-backend-html.md).

## Limits

- Tested in Edge and Chrome, not in Firefox or Safari.
- The system font of macOS is spaced by its size: at two pixels a unit the text has the width of the unit size, twice, not that of a font twice as large. The ink test allows for it.
- The demo measures with the browser. canvas-protocol's fixed measurer works on Miser too, from unicode-backend-cl-unicode 0.8.0.
- The chart is a picture to assistive technology: the canvas has a label, its values are not text ([cl-stack#1515](https://github.com/egao1980/cl-stack/issues/1515)).
- The drawn user interface (`ui-backend-rendered`, the gallery) is the next slice: [cl-stack#1514](https://github.com/egao1980/cl-stack/issues/1514).
