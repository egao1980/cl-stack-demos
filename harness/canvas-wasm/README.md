# Curve Lab

Edit a function in Common Lisp and see its curve change in an open browser tab.
The REPL compiles each expression to an import-free WebAssembly module in memory.
The browser calls its `transform(x, gain)` export at 513 evenly spaced points
from −1 to 1 and draws the result in SVG.

[Desktop preview](curve-lab.png) · [Mobile preview](curve-lab-mobile.png) · [Recorded REPL and browser results](demo-output.txt)

## Start

From the repository root, use [cl-repo](https://github.com/egao1980/cl-repository)
and SBCL to launch a clean REPL with the published dependencies.

```sh
cd harness/canvas-wasm
cl-repo run -- sbcl --noinform --no-sysinit --no-userinit
```

Evaluate these forms in order and leave the REPL open.

```lisp
(require "asdf")
(asdf:load-system "harness-demos-canvas-wasm")
(live-chart:start)
```

Open the returned URL, normally [http://127.0.0.1:18468/](http://127.0.0.1:18468/).
To use another port, call `(live-chart:start :port 18469)`. The initial function
is gain × x × (2.5x² − 1.75). Drag **Gain** or focus it and use the arrow keys.
The orange point marks the sample at x = 0.5.

## Publish a replacement

Set gain to 1.5 with the End key. Run each example separately in the same
REPL and watch the revision and sample in the same browser tab.

```lisp
;; gain × x² gives 0.375
(live-chart:publish
 '(f64.mul (local.get 1)
   (f64.mul (local.get 0) (local.get 0))))

;; gain × x³ gives 0.1875
(live-chart:publish
 '(f64.mul (local.get 1)
   (f64.mul (local.get 0)
    (f64.mul (local.get 0) (local.get 0)))))
```

`publish` takes trusted folded WAT as Lisp data. Local 0 is x, local 1 is gain,
and both arguments and the result are f64. Build expressions at the REPL,
including constants computed by Lisp.

```lisp
(let ((offset (/ 1d0 8)))
  (live-chart:publish
   `(f64.add (f64.const ,offset)
     (f64.mul (local.get 1) (local.get 0)))))
```

A successful publication returns an increasing revision number.
`(live-chart:current-module)` returns a copy of the octets and the associated
revision as two values. A type error such as `(live-chart:publish '(i32.const 4))`
signals `stack-wasm:wasm-validation-error` and leaves the revision unchanged.
A valid module can still fail at sample time. Try
`(live-chart:publish '(f64.div (local.get 0) (f64.const 0d0)))` to see the
browser retain its last good curve. Publish the quadratic again to recover.

## How updates reach the page

Canvas and the HTMX transport render the page and serve same-origin assets.
Each tab fetches `/current.wasm` with its `X-Revision` header. The `/events`
stream announces the current revision on connection and after each change.
A slow client can skip intermediate revisions. The server retains one module.
Each tab keeps its own gain, so moving the slider needs no network requests.

The listener binds to loopback. Only the REPL publishes code. Use trusted,
terminating expressions because the browser runs the function on its UI thread.

## Stop and test

```lisp
(live-chart:stop)
```

Stopping closes the listener and streams. You can still publish while stopped.
Starting again in the same REPL serves the latest publication.

Run `cl-repo test` in this directory to check publication, execution of the
generated binaries, snapshot stability and validation rollback. The interactive
checks above exercise the browser separately.
