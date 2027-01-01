# web-worker-drawn-ui demo: widgets drawn by Lisp in the browser

`harness-demos-web-worker-drawn-ui` is the demo of [`ui-backend-rendered-html`](https://github.com/egao1980/ui-backend-rendered-html) 0.1.1 ([cl-stack#1514](https://github.com/egao1980/cl-stack/issues/1514)). A Common Lisp image (Miser in WebAssembly) in a web worker runs the programs of `ui-protocol/gallery`. Lisp lays out and draws every widget on one canvas of the page. The programs are the gallery's own, unchanged.

[Video](drawn-ui.mp4): Tab, the counter, typing, an input method, a smaller box, the dark scheme, the wheel, all programs of the gallery, then the page for a static host: with the server stopped, and with taps on a telephone-sized screen. Output: [`demo-output.txt`](demo-output.txt). The same on Windows, in Edge: [video](drawn-ui-windows.mp4), [`demo-output-windows.txt`](demo-output-windows.txt).

| Piece | Here it |
|---|---|
| `ui-protocol` 0.29.1 and its gallery | the programs: a model, an update, a view |
| `ui-layout` 0.7.2, `ui-backend-rendered` 0.1.4 | place and draw the widgets, keep the focus, edit text |
| `ui-backend-rendered-html` 0.1.1 | brings the page's pointer, keys, text and input methods to Lisp, and the cursor, the text field and the clipboard to the page |
| `canvas-backend-html` | draws on the `OffscreenCanvas`, measures text with the browser |
| `cl-stack-web-worker` 0.5.1, `concurrency-protocol` 0.5.0 | carry the calls; each run is a thread of its own, here a fiber |
| `app-package-backend-pwa` 0.3.0 | writes the same application as a page to install, for a static host |

**It is not accessible yet.** A screen reader finds one labelled canvas. The design is settled and not built ([cl-stack#1515](https://github.com/egao1980/cl-stack/issues/1515)). A page that does not need the drawn look is better off with `ui-wire`'s DOM view.

## Run it

On macOS or Linux, with a built checkout of `egao1980/miser` ([`build.sh`](build.sh) says what it needs):

```sh
cd harness/web-worker-drawn-ui
MISER=<checkout> BROWSER='/Applications/Google Chrome.app/Contents/MacOS/Google Chrome' ./build.sh
node web/serve.js work/out/site 8497
```

On Windows, with Docker, `cl-repo`, Node 20 or later and Edge or Chrome ([`build.ps1`](build.ps1)). The checkout needs no build, only Miser's port of ASDF (`sbcl --script tools/libraries.lisp asdf`):

```powershell
cd harness/web-worker-drawn-ui
pwsh build.ps1 -Miser <checkout>      # nine minutes
node web/serve.js work/out/site 8497
```

Then open <http://127.0.0.1:8497/>. `VIDEO=1` or `-Video` makes the video again.

## The page for a static host

`build.sh` also writes `work/packages/drawn-ui-0.1.0-pwa/`, with [`packaging/`](packaging/) and the page in [`web/app/`](web/app/). Copy the directory to any static host, below any path. The world is packed and the worker unpacks it, so a host that compresses nothing will do. After the first visit it starts without the network, and it can be installed.

```sh
node ../web-worker-pwa/web/serve.js work/packages/drawn-ui-0.1.0-pwa 8497
```

- **The worker** is the package's own. [`worker-ui.js`](web/app/worker-ui.js) gives it the canvas that `pwa.start`'s `transfer` moved there, and posts Lisp's notes to the page.
- **The box** has its size before Lisp is there, and says that it loads, or why it does not start.
- **On Windows** `build.ps1` does not make this page yet.

### On a telephone

In Chrome's touch emulation, 390 by 664 at two pixels a unit. Not on a real telephone.

| | |
|---|---|
| A tap | works as a click: buttons, the arrows of a number, check boxes, dropdowns, menus, tabs, lists |
| Typing | a tap into a field gives the focus to the page's text field. The screen keyboard itself is not in the emulation; what iOS does is in [the host's limits](https://github.com/egao1980/ui-backend-rendered-html#limits) |
| Dragging | moves a slider and a scroll bar. Dragging the content does not scroll it, and a long press opens no menu ([ui-backend-rendered-html#7](https://github.com/egao1980/ui-backend-rendered-html/issues/7)) |
| The page | scrolls from outside the box only |

## How the world is made

`build.sh` makes the world with `cl-repo bundle --target emscripten/wasm32`. That command fails on Windows ([cl-repository#672](https://github.com/egao1980/cl-repository/issues/672)). `build.ps1` exports the sources with `cl-repo sync --target` instead, and does the rest in the toolchain container of [`wasm-worker/`](../wasm-worker/) ([`web/bundle-in-container.sh`](web/bundle-in-container.sh)).

- Choose a program. `?program=form` opens one directly.
- Press Tab: the focus moves inside the canvas, and leaves it after the last widget.
- Type in the form, also with an input method. Select, copy, paste.
- Drag the corner of the frame, zoom, or switch the system to dark.

## The application

[`src/app.lisp`](src/app.lisp) has one line for the host, `start-html-ui` with a program of the gallery. The rest are the page's operations: `programs`, `run`, `end`, and `state` and `refusals` for the tests.

[`web/page.js`](web/page.js) calls `renderedUi.attach` with the canvas, and gives it the worker's notes. To change the program it ends the old run first and then attaches again.

## Tests

[`web/measure.js`](web/measure.js) works the page in headless Chrome or Edge with a new profile, with the browser's own mouse, keyboard and input method events: 24 checks. They look at the program's model, the page's focus, the clipboard and the size of the canvas. Two of them only compare screenshots for a difference.

[`web/check-app.js`](web/check-app.js) uses the page for a static host, served below `/site/` as GitHub Pages serves it: 27 checks. The first visit, what speaks against installing, every program, typing, the dark scheme, a second tab, a start with the server stopped, the telephone, and a start that fails.

The first runs found two faults that the host's own tests had not: a run that could not be ended on fibers, and typed text that was lost when the page gave the focus to the stage. Both are fixed in 0.1.0.

## Measured

Headless browsers, server on the same machine, from the committed runs ([`measurements.json`](measurements.json), [`measurements-windows.json`](measurements-windows.json)). Times vary from run to run. The Windows run is from before ui-backend-rendered 0.1.4 and cl-stack-web-worker 0.5.1. The Windows machine was doing other work: its first frame took between 954 and 1597 ms in seven runs.

| | Chrome 160, macOS, Apple silicon | Edge 159, Windows, Ryzen 9 5950X |
|---|---|---|
| First frame after the page started, median of 7 first visits, `vocabulary` | 583 ms (the world boots in 19 ms) | 1577 ms (58 ms) |
| From the input to the frame, median of 30: `counter` (Enter) | 40.3 ms, at worst 55.8 | 17 ms, at worst 47.5 |
| …`form` (a character) | 38 ms, at worst 43.1 | 37.5 ms, at worst 49.6 |
| …`vocabulary` (Tab) | 39.5 ms, at worst 54.6 | 39.5 ms, at worst 81.8 |
| …`vocabulary`, light to dark or back | 41.7 ms, at worst 43.7 | about 500 ms |
| …`vocabulary`, another width: laid out again | 122 ms, at worst 144.3 | about 200 ms |
| 300 moves of the pointer in 30 bursts | 10 messages to Lisp | 10 |
| Download of a first visit, brotli | 2.06 MB in 15 files; the world is 1.91 MB, the host's JavaScript 4.8 kB | the same |
| WebAssembly memory | 28.1 MiB at the start, 40.5 after all the checks | 48.6 MiB |

The page for a static host sends 3.8 MB on a first visit, 3.5 of them the world with gzip; brotli would save 1.6 MB, but GitHub Pages does not send it. First frame, one run each, `form`: 349 ms on the first visit, 295 ms with the server stopped.

A switch between light and dark took about 300 ms here with ui-backend-rendered 0.1.3: it solved the layout again and measured the texts again. Now only the pictures are made again. With both versions in the page for a static host, same browser: 305 ms before, 29 to 42 ms after.

The time of a frame is from the page sending the input to the page hearing that the frame is drawn. Nearly all of it is Lisp: the update, the layout and the drawing. When nothing happens, the loop does not turn and nothing is drawn.

## Limits

- Tested in Chrome on macOS and Edge on Windows only. Not in Firefox or Safari, and on no real telephone.
- A change of the pixel ratio while the page is open is tested with a stand-in for the browser only: Chrome's device emulation does not tell the page. Pages opened at ratio 1 and 2 are tested in Chrome.
- The input method is driven through the developer tools, not a real one of the system.
- A program's `:task` commands do not work in a web worker yet ([ui-protocol#140](https://github.com/egao1980/ui-protocol/issues/140)).
- The page for a static host starts a second later in a second tab ([app-package-backend-pwa#7](https://github.com/egao1980/app-package-backend-pwa/issues/7)).
- The limits of the host are in [its README](https://github.com/egao1980/ui-backend-rendered-html#limits).
