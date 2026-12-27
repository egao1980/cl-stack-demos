# htmx per-app context

`harness-demos-htmx-context` shows **rpc-backend-htmx 0.8.0**'s per-app context ([rpc-backend-htmx#35](https://github.com/egao1980/rpc-backend-htmx/issues/35)), from GHCR.

One handler table serves two workspaces. Each workspace is its own `htmx-app` over the same transport, with the workspace struct as `:context`. Handlers find it with `(htmx-context)`. There is no global table and no binding around the app.

Everything is in [`src/demo.lisp`](src/demo.lisp). [`demo-output.txt`](demo-output.txt) is the last run (rpc-backend-htmx 0.12.0, SBCL 2.6.11, macOS arm64), with the SBCL banner and compile lines left out.

## Run

```bash
cd harness/htmx-context
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-htmx-context")' \
  --eval '(harness-demos-htmx-context:run-demos)'
```

It runs in-process through the in-image htmx client (`make-htmx-client`). No port is opened.

## Sections

| # | What it shows |
|---|---------------|
| 1 | `enqueue` (`:notify`, POST → 204) pushes a job onto the app's own workspace. The structs given as `:context` are the ones changed: the same object, never copied. |
| 2 | `status` (`:call-response`) on app A and app B: each sees its own workspace. |
| 3 | `progress` (`:call-stream`): the SSE writer runs after the app returned and still reads the right workspace. |
| 4 | `jsonrpc-handler transport table :context beta`: the same table over JSON-RPC. |
| 5 | Failure path: an app with no `:context`. `current-workspace` signals `no-app-context` with a `use-value` restart. With no handler, the htmx error boundary answers 500 with the condition's report. Over JSON-RPC, a caller's `handler-bind` picks `use-value` with a guest workspace. |
| 6 | A POST from another origin gets a 403 in an app with no `:sessions` and no `:token` (0.9.0, [#42](https://github.com/egao1980/rpc-backend-htmx/issues/42)). `:trusted-origins` lets one origin through. |
| 7 | A page with a disabled button: a POST to an unchecked handler still runs it, because the server keeps no page state. The handler that checks for itself answers 409. |
| 8 | A page whose name was rebound to 127.0.0.1 is same-origin for the browser. The app refuses it by its Host, GET and POST (0.10.0, [#45](https://github.com/egao1980/rpc-backend-htmx/issues/45)). `:allowed-hosts` lists other names. |
| 9 | The same rule around a plain Clack app: `wrap-cross-origin` ([middleware-cross-origin](https://github.com/egao1980/middleware-cross-origin)), and `session-handler`, which has it built in. |
| 10 | A GET from another page: an `<img>` or a `fetch` gets a 403, a link works. A `:notify` entry takes POST only (0.11.0, [#43](https://github.com/egao1980/rpc-backend-htmx/issues/43)). |
| 11 | A one-time URL that another program read in the process list (0.12.0, `:token-lifetime`, `:on-token-replay`; middleware-token-gate 0.2.0). Its second use ends the session and tells the app. After its lifetime the URL opens nothing. |

```lisp
(defvar *app* (rh:htmx-app transport table :context workspace))

(defun progress (stream &key)            ; a :call-stream entry
  (let ((ws (rh:htmx-context)))           ; still WORKSPACE here
    (rpc:rpc-send stream (cons "row" (workspace-name ws)))))
```
