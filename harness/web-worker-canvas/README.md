# web-worker-canvas demo: a chart that Lisp draws in the browser

`harness-demos-web-worker-canvas` is the demo of [`canvas-backend-html`](https://github.com/egao1980/canvas-backend-html) 0.1.0 ([cl-stack#1513](https://github.com/egao1980/cl-stack/issues/1513)): a Common Lisp image (Miser in WebAssembly) in a web worker builds a chart with `canvas-protocol` and draws it on a canvas of the page. The page passes a size and nothing else.

| Piece | Here it |
|---|---|
| `cl-stack-web-worker` 0.4.1, `js-bridge-backend-miser` 0.1.0 | starts the application and carries the calls |
| `canvas-protocol` 0.22.0 | builds the chart as a draw list, and judges the conformance pictures |
| `canvas-backend-html` 0.1.0 | sends the draw list as one batch, draws it on the `OffscreenCanvas`, measures text with the browser |

[Video](chart.mp4) (14 s): the chart, more points, the canvas resized, pixel ratio 2, the dark scheme, animation. Output: [`demo-output.txt`](demo-output.txt).

## Run it

```powershell
cd harness/web-worker-canvas
pwsh build.ps1 -Miser <checkout of egao1980/miser>      # six minutes, once
node web/serve.js work/out/site 8496
```

Then open <http://127.0.0.1:8496/>. The page has to come over HTTP, and says so when it is opened as a file. <http://127.0.0.1:8496/tests.html> runs the browser tests and shows the pictures they compare.

- **Drag the corner** of the chart: Lisp lays it out again for the new size, it is not stretched.
- **Points** sends a number; Lisp draws a new chart.
- **Animate**: Lisp asks the browser for each frame (`requestAnimationFrame` in the worker) and tells the page when one is drawn.
- Zoom the page, move the window to another screen, or switch the system to dark: the picture follows the pixel ratio and the colour scheme.

`build.ps1` needs Docker, `cl-repo`, Node 20 or later, Edge or Chrome, and `ffmpeg`. It uses the toolchain container of the neighbour [`wasm-worker/`](../wasm-worker/), builds the VM from a pinned commit of Miser, loads the application on it, saves the world whole and stripped, and **fails if the site names the build machine** (its host name, the user name, a workspace path) ([`web/build-site.sh`](web/build-site.sh)). Then it runs the site under Node.js and in a headless browser with a new profile, and makes the video from the browser's frames ([`web/measure.js`](web/measure.js)):

```powershell
ffmpeg -y -framerate 8 -i work/out/frames/f%04d.png -vf scale=900:-2 -c:v libx264 -pix_fmt yuv420p -crf 30 -movflags +faststart chart.mp4
```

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

The page ([`web/index.html`](web/index.html), [`web/page.js`](web/page.js)) transfers its canvas to the worker and sends `show` when its box, the pixel ratio or the colour scheme changes: one request at a time, and what changed meanwhile goes into the next. [`web/worker.js`](web/worker.js) attaches the canvas for Lisp (`htmlCanvas.attach`).

## Tests

| Level | What | Count |
|---|---|---|
| Node.js on the worker VM ([`web/node-test.js`](web/node-test.js)) | The stripped and the whole world load. canvas-protocol runs on Miser: a chart, bounds, the recording renderer, a frozen page. Lisp's batch crosses the real bridge and `html-canvas.js` reads it. Node.js has no canvas: a context that records its calls stands in, so no pixel and no font is tested here | 10 on each world |
| Headless Edge ([`web/tests.html`](web/tests.html), [`web/measure.js`](web/measure.js)) | canvas-protocol's 41 draw conformance cases, drawn by Lisp, read back as pixels and judged by Lisp with the judge's own tolerances. Text widths against the page's `measureText`. Ink of drawn texts against the browser's bounding box. The worker's picture against the page's. Frames, refusals, a missing font. Then the page as a person uses it | 25 |

The backend's own 28 tests run on SBCL with the loopback bridge, in its repository.

## Measured

Headless Edge 159 on Windows x64, server on the same machine, from the committed run ([`measurements.json`](measurements.json)). Times vary by some tens of milliseconds from run to run. The chart has 112 draw operations.

| | |
|---|---|
| First picture after the page started, median of 7 first visits | 307 ms (the world boots in 34 ms, Lisp draws for 193.9 ms) |
| A later picture, median of 30 | 70.3 ms, of which Lisp 70 ms |
| …of that: building the chart's draw list / resolving and encoding / the call | 31 / 17 / 8 ms |
| JavaScript drawing the batch | 0.167 ms |
| One call of JavaScript from Lisp | 0.2008 ms |
| The same batch posted to the page and drawn there | 77.4 ms |
| Animation | 13.1 frames a second |
| The 41 conformance cases | 5.2 s |
| Download of a first visit, brotli | 1.26 MB in 13 files; the world is 1.12 MB |
| WebAssembly memory | 25.875 MiB |

**Lisp is the frame time.** The canvas and the bridge cost a fifth of a millisecond each; the rest is Miser building and encoding the picture. The design notes with the reasons are in [canvas-backend-html.md](https://github.com/egao1980/cl-stack/blob/main/docs/capabilities/canvas-backend-html.md).

## Limits

- Tested in Edge only, not in Firefox or Safari.
- The demo measures with the browser. canvas-protocol's fixed measurer works on Miser from unicode-backend-cl-unicode 0.8.0 ([#49](https://github.com/egao1980/unicode-backend-cl-unicode/issues/49)); the committed run was made with 0.7.0 and shows the condition.
- The chart is a picture to assistive technology: the canvas has a label, its values are not text ([cl-stack#1515](https://github.com/egao1980/cl-stack/issues/1515)).
- The drawn user interface (`ui-backend-rendered`, the gallery) is the next slice: [cl-stack#1514](https://github.com/egao1980/cl-stack/issues/1514).
