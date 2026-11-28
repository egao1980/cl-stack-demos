# ui-protocol U0 demo: the headless backend

`harness-demos-ui-headless` runs **ui-protocol 0.2.0** (U0) and its `ui-protocol/headless` backend from GHCR. It drives the `ui-protocol/gallery` programs, the programs every backend probe runs. The headless backend applies the reconciler's ops to a Lisp tree and logs them, on a virtual clock and with no display, so the op log is the same on every OS. A webview (U1) or IUP (U2) backend receives the same ops. Brief: cl-stack [`docs/capabilities/ui.md`](https://github.com/egao1980/cl-stack/blob/main/docs/capabilities/ui.md).

Every value printed comes from the run. The self-checks compare it with what the brief says, and the summary line counts the mismatches. [`demo-output.txt`](demo-output.txt) is the output of the last run, with home paths replaced by `~`.

## Run

```bash
cd harness/ui-headless
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-ui-headless")' \
  --eval '(harness-demos-ui-headless:run-demos)' > demo-output.txt 2>&1
```

It needs SBCL and `cl-repo`. It has no network, model or display step, and a run takes a few seconds.

## What each section shows

1. **The gallery through its scripts.** Each of the seven gallery programs is mounted on a fresh headless backend: counter, form, todo, browser, windows, clock and unlabelled. Its script runs (a native event then one batch, or the virtual clock moving), and its checks are compared with the native state. The section prints the op counts and the failed checks for each program (none).
2. **The op log of a first mount and an update.**
   - The counter's first mount: four `:create` ops, each with the node's props in their fixed order, then `:insert` ops, and finally the window under the app (handle 0).
   - A click on the disabled "-" is dropped: `ui-fire` returns NIL, and the step processes 0 messages and applies no ops.
   - A click on "+" is two `:set` ops (the text, and "-" becoming enabled), with nothing re-created.
   - Three clicks before the next step are one batch: one view, one reconcile, and one `:set` of the text.
3. **A keyed reorder.**
   - Three todo rows are keyed by their id.
   - "Reverse" moves them with `:remove` and `:insert` on the same handles: no `:create`, no `:destroy`, and every row keeps its handle.
   - Removing the middle row is one `:remove` and one `:destroy` of its handle.
4. **`ui-call` and `ui-send` from another thread.**
   - A worker thread calls `(ui-call f :wait t)`. `f` runs on the UI thread, here SBCL's `main thread`, and the worker gets its values.
   - The worker sends three `:inc` messages with `ui-send` and reads the model with `ui-model` (3).
   - A `ui-call` whose function signals re-signals the condition in the worker.
   - `ui-step` called from another thread signals `ui-wrong-thread`, naming the operation.
5. **A restart used live.**
   - The demo's METER program divides by zero in `ui-update` on a reading of 0.
   - The handler prints the `ui-update-error`: the message, the cause, the program, the model so far, and the restarts (`retry-message`, `skip-message`, `abort-run`, …).
   - It then redefines `ui-update` in the running image and invokes `retry-message`.
   - The same batch goes on (3 messages), the model is `(25 :off-scale 20)`, and a later 0 needs no handler.
6. **`a11y-violations`.**
   - The unlabelled gallery program's view has three violations: an icon button with an empty label, a text input with no label (`:unnamed`), and a drawing view with no label or description (`:unnamed-image`).
   - Its siblings named through `:a11y :label` pass.
   - The other six gallery programs have none.
