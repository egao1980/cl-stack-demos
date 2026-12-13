# lisp-mcp: inspector handles

`harness-demos-lisp-mcp-inspect` drives **lisp-mcp 0.20.0** ([egao1980/lisp-mcp#109](https://github.com/egao1980/lisp-mcp/issues/109)) over stdio, the way an MCP client does: a child SBCL runs lisp-mcp's `main`, the demo is the client. An image has one inspector per connection, so two clients walking it at once used to see each other's views. Now `inspect` names a handle (`[inspector i3]`) and `inspect-part` / `inspect-back` / `inspect-action` take it. Everything is in [`src/demo.lisp`](src/demo.lisp); [`demo-output.txt`](demo-output.txt) is the last run.

## Run

```bash
cd harness/lisp-mcp-inspect
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-lisp-mcp-inspect")' \
  --eval '(harness-demos-lisp-mcp-inspect:run-demos)' > demo-output.txt 2>&1
```

SBCL, `cl-repo` and Roswell (`repl-spawn`'s default `ros +Q run`). About 30 s. `run-demos` returns `T` when every check passes.

## What each section shows

1. **Two clients, each with its handle.** Threads ALPHA and BRAVO share one server and one Swank image. Each does 10 rounds of `inspect` → `inspect-part` (the inner vector) → `inspect-back`, passing its handle. Every view is its own: when the other client moved the inspector, the server built the view again (root, then the parts the handle took) under the connection's turn.
2. **The same walk without handles.** The 0.19 behaviour: calls act on whatever view the inspector shows, and a good share of the views belong to the other client.
3. **Failure path.** `inspect-part` with a handle the server does not know: a tool error, `Inspector i99999 is unknown or forgotten; call inspect again`. The demo signals it as `TOOL-ERROR`; the handler takes the `INSPECT-AGAIN` restart, which inspects again and takes the part from the new handle.
4. **Frame eval on Swank.** `debug-eval-in-frame` answers `=> :FRAME-VALUE` with no newlines around the value: repl-protocol 0.12.2 ([repl-protocol#68](https://github.com/egao1980/repl-protocol/issues/68)) trims what Swank's pprint added, so lisp-mcp no longer trims it itself.
