# web-worker-app demo: a Lisp application on the web-worker facade

`harness-demos-web-worker-app` shows **cl-stack-web-worker 0.1.0** and **js-bridge-protocol 0.1.0** ([cl-stack#1478](https://github.com/egao1980/cl-stack/issues/1478)) from GHCR: the facade for an application that runs as a Common Lisp image in a web worker, and the bridge between that image and JavaScript.

The application is [`src/app.lisp`](src/app.lisp): four operations the page can call, `main` and `entry`. It names the facade and protocols only, no backend and no Lisp implementation. The tour is in [`src/demo.lisp`](src/demo.lisp). [`demo-output.txt`](demo-output.txt) is the output of the last run, on Windows x64 with SBCL 2.6.11.

**No browser in this run.** The page is played by the loopback bridge of `js-bridge-protocol`, so the same application code runs on any Lisp. A run in a browser needs the VM glue (`js-bridge-backend-miser`), which waits for [miser#80](https://github.com/egao1980/miser/issues/80); the neighbour [`wasm-worker/`](../wasm-worker/) shows the Miser image in a worker without the facade.

## Run

```bash
cd harness/web-worker-app
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require :asdf)' \
  --eval '(asdf:load-system :harness-demos-web-worker-app)' \
  --eval '(uiop:quit (if (harness-demos-web-worker-app:run-demos) 0 1))'
```

On Windows with Roswell, put `ros +Q run` in place of `sbcl`. `run-demos` returns NIL if any check fails.

## What each section shows

1. **Start.** `start-app` fills the bridge, the event backend (`"web-worker"`) and the console log backend, and loads the configuration: [`app.toml`](app.toml), then the page's values (`config.get`), which win. An array in the page's values is left out with the warning `page-value-ignored`. `storage-settings` says where storage would be mounted.
2. **The page calls Lisp.** A `call` message for the operation `greet`; the answer carries the id and the value, built with a configuration value the page set.
3. **Lisp calls JavaScript.** The operation `title` reads and sets the page's title with `js-call` and logs a record, which arrives as one `console.log` call.
4. **A timer is a later message.** `remind` sets a timer with `event-protocol:sleep*` and answers at once. The callback runs when the page's `result` message for `timer.set` comes in.
5. **Failures.** A failing operation, an unknown operation and text that is no message are each answered with the condition's name and report, and logged at `error`. On the Lisp side a JavaScript function the page lacks is `js-function-missing` with `use-value` and `retry`; no bridge is `no-js-bridge`.
6. **One thread.** `run` with a timer outstanding signals `event-would-block` (restart `continue`); `register-io` and `submit` signal `unsupported-operation`, and `continue` on `submit` runs the thunk on the loop.
7. **What may load.** `cl-stack-web-worker/load-policy`: the facade's own closure refuses nothing; `process-backend-uiop` is forbidden with feedback, permitted on a target that provides processes; `assert-loadable` on an application that names it signals `system-not-loadable` with the explanation of `policy-protocol`.

## Notes

- Found while building it: `cl-stack-config:load-config` reads the process environment when `:environ` is an empty list (filed on cl-stack-config).
