# ui-hello-world: the smallest UI program that runs on every backend

A greeter: a name field, **Greet** and **Reset**. It is written once against `ui-protocol` and runs unchanged with no display, in a terminal, as a web page and with native widgets. Start here; [`ui-app`](../ui-app/) is the larger example.

## Read the code in this order

1. [`src/hello.lisp`](src/hello.lisp), about 100 lines, is the whole application and names no backend:
   - **the model**: a plist, the name and how often Greet was pressed;
   - **the program's decisions** as Datalog rules (`*hello-rules*`): is Greet enabled, which hint to show, is the greeting plain or loud. The view asks the rules; it has no `if` about the state;
   - **update**: a message from the UI gives the next model;
   - **the view**: one tree. The form is a `choose` with two alternatives, one row or stacked;
   - **the layout decision** as a rule (`*view-rules*`): a view is wide when it reports room for 60 columns.
2. [`src/backends.lisp`](src/backends.lisp) is the only file that names the backends: how to make each one, and the `:columns` fact its display reports.
3. [`src/main.lisp`](src/main.lisp) has the script, which uses the greeter through `ui-act` and reads it back through `ui-tree`, and `main`.

## What decides what

| Decision | Where | From |
|---|---|---|
| Greet enabled, the hint, plain or loud | `*hello-rules*` | the model, as the facts `(name-length N)` and `(greetings N)` |
| Form in one row or stacked | `*view-rules*`, for each view | the fact `:columns` the view reports |

The second decision is not the program's: `ui-view` returns both alternatives, and the run chooses for each view. When a view's fact changes (the script sets `:columns` to 20, as a resized window would), the form changes and neither `ui-update` nor `ui-view` is called.

| Backend | Reports | Form |
|---|---|---|
| headless | nothing | stacked |
| terminal | 40 columns | stacked |
| web page | 100 columns | one row |
| native widgets | 80 columns | one row |

## Run it

Needs SBCL and `cl-repo`. The tour opens a native window for a moment, so it needs a display.

```sh
cl-repo sync
cl-repo run -- sbcl --non-interactive --no-userinit --eval "(require :asdf)" \
  --eval "(asdf:load-system :harness-demos-ui-hello-world)" \
  --eval "(harness-demos-ui-hello-world:main)"
```

That is the tour: the same script on all four backends, with a line for each. It exits with 0 when every check held, and its output is [`demo-output.txt`](demo-output.txt) (the compiler output before the first backend is cut).

## Recordings

[`recordings/`](recordings/) has the script filmed on the three backends that show something: [`tui.mp4`](recordings/tui.mp4), [`webview.mp4`](recordings/webview.mp4), [`iup.mp4`](recordings/iup.mp4), and an [`index.html`](recordings/index.html) that plays them side by side. Each film is the same seven steps; in the sixth the display reports 20 columns and the form changes from one row to stacked.

The recorder is a second system, `harness-demos-ui-hello-world/record` ([`src/record.lisp`](src/record.lisp)), so that the greeter needs no browser. It passes a function to the script that is called after every step, and takes its frame there. It needs Chrome or Chromium and ffmpeg; the native film is captured by window number and is made on macOS only.

```sh
cl-repo run -- sbcl --non-interactive --no-userinit --eval "(require :asdf)" \
  --eval "(asdf:load-system :harness-demos-ui-hello-world/record)" \
  --eval "(harness-demos-ui-hello-world.record:main)"
```

## Use it yourself

To use the greeter yourself, give `main` a backend: `tui`, `webview` (opens your browser) or `iup`.

```sh
cl-repo run -- sbcl --no-userinit --eval "(require :asdf)" \
  --eval "(asdf:load-system :harness-demos-ui-hello-world)" \
  --eval "(harness-demos-ui-hello-world:main '(\"tui\"))"
```
