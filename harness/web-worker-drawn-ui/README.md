# web-worker-drawn-ui demo: widgets drawn by Lisp in the browser

`harness-demos-web-worker-drawn-ui` is the demo of [`ui-backend-rendered-html`](https://github.com/egao1980/ui-backend-rendered-html) 0.1.0 ([cl-stack#1514](https://github.com/egao1980/cl-stack/issues/1514)). A Common Lisp image (Miser in WebAssembly) in a web worker runs the programs of `ui-protocol/gallery`. Lisp lays out and draws every widget on one canvas of the page. The programs are the gallery's own, unchanged.

[Video](drawn-ui.mp4): Tab, the counter, typing, an input method, a smaller box, the dark scheme, the wheel, and all programs of the gallery. Output: [`demo-output.txt`](demo-output.txt).

| Piece | Here it |
|---|---|
| `ui-protocol` 0.29.1 and its gallery | the programs: a model, an update, a view |
| `ui-layout` 0.7.2, `ui-backend-rendered` 0.1.3 | place and draw the widgets, keep the focus, edit text |
| `ui-backend-rendered-html` 0.1.0 | brings the page's pointer, keys, text and input methods to Lisp, and the cursor, the text field and the clipboard to the page |
| `canvas-backend-html` | draws on the `OffscreenCanvas`, measures text with the browser |
| `cl-stack-web-worker` 0.5.0, `concurrency-protocol` 0.5.0 | carry the calls; each run is a thread of its own, here a fiber |

**It is not accessible yet.** A screen reader finds one labelled canvas. The design is settled and not built ([cl-stack#1515](https://github.com/egao1980/cl-stack/issues/1515)). A page that does not need the drawn look is better off with `ui-wire`'s DOM view.

## Run it

On macOS or Linux, with a built checkout of `egao1980/miser` ([`build.sh`](build.sh) says what it needs):

```sh
cd harness/web-worker-drawn-ui
MISER=<checkout> BROWSER='/Applications/Google Chrome.app/Contents/MacOS/Google Chrome' ./build.sh
node web/serve.js work/out/site 8497
```

Then open <http://127.0.0.1:8497/>. `VIDEO=1` makes the video again. There is no `build.ps1` yet, and Windows is not tried ([#743](https://github.com/egao1980/cl-stack-demos/issues/743)).

- Choose a program. `?program=form` opens one directly.
- Press Tab: the focus moves inside the canvas, and leaves it after the last widget.
- Type in the form, also with an input method. Select, copy, paste.
- Drag the corner of the frame, zoom, or switch the system to dark.

## The application

[`src/app.lisp`](src/app.lisp) has one line for the host, `start-html-ui` with a program of the gallery. The rest are the page's operations: `programs`, `run`, `end`, and `state` and `refusals` for the tests.

[`web/page.js`](web/page.js) calls `renderedUi.attach` with the canvas, and gives it the worker's notes. To change the program it ends the old run first and then attaches again.

## Tests

[`web/measure.js`](web/measure.js) works the page in headless Chrome with a new profile, with the browser's own mouse, keyboard and input method events: 22 checks. They look at the program's model, the page's focus, the clipboard and the size of the canvas. Two of them only compare screenshots for a difference.

The first runs found two faults that the host's own tests had not: a run that could not be ended on fibers, and typed text that was lost when the page gave the focus to the stage. Both are fixed in 0.1.0.

## Measured

Headless Chrome on macOS, Apple silicon, server on the same machine, from the committed run ([`measurements.json`](measurements.json)). Times vary from run to run.

| | |
|---|---|
| First frame after the page started, median of 7 first visits, `vocabulary` | 566 ms (the world boots in 19 ms) |
| From the input to the frame, median of 30: `counter` (Enter) | 47.7 ms, at worst 58.4 |
| …`form` (a character) | 39.4 ms, at worst 40.8 |
| …`vocabulary` (Tab) | 34.2 ms, at worst 55.4 |
| 300 moves of the pointer in 30 bursts | 10 messages to Lisp |
| Download of a first visit, brotli | 2.06 MB in 15 files; the world is 1.91 MB, the host's JavaScript 4.8 kB |
| WebAssembly memory | 48.6 MiB |

The time of a frame is from the page sending the input to the page hearing that the frame is drawn. Nearly all of it is Lisp: the update, the layout and the drawing. When nothing happens, the loop does not turn and nothing is drawn.

## Limits

- Tested in Chrome on macOS only. Not in Firefox or Safari, and not on a phone.
- A change of the pixel ratio while the page is open is tested with a stand-in for the browser only: Chrome's device emulation does not tell the page. Pages opened at ratio 1 and 2 are tested in Chrome.
- The input method is driven through the developer tools, not a real one of the system.
- A program's `:task` commands do not work in a web worker yet ([ui-protocol#140](https://github.com/egao1980/ui-protocol/issues/140)).
- The limits of the host are in [its README](https://github.com/egao1980/ui-backend-rendered-html#limits).
