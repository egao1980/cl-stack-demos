# Concurrent stdio RPC and transport errors

`harness-demos-rpc-stdio-serve` runs **rpc-backend-stdio 0.9.0** with **rpc-protocol 0.4.0** from GHCR. A server and a client talk newline JSON-RPC over in-memory pipes. The server's handler stands in for lisp-mcp: `spawn` takes 2 s (`repl-spawn`), `list` answers at once (`repl-list`), `deep` recurses until the stack runs out.

Everything is in [`src/demo.lisp`](src/demo.lisp). [`demo-output.txt`](demo-output.txt) is the last run, from its first banner on. It takes about 5 s.

## Run

```bash
cd harness/rpc-stdio-serve
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-rpc-stdio-serve")' \
  --eval '(harness-demos-rpc-stdio-serve:run-demos)' > demo-output.txt 2>&1
sed -n '/^rpc-backend-stdio /,$p' demo-output.txt > demo-output.tmp && mv demo-output.tmp demo-output.txt
```

## Scenes

1. **`rpc-serve … :dispatch :reader`** (the default, as before 0.6.0). The client sends `spawn`, then `list` 0.1 s later. `list` waits behind `spawn`: both answer after about 2 s.
2. **`:dispatch :concurrent`**, `:barrier-methods '("initialize")` on the server's transport. `initialize` answers first; then `list` answers after 0.1 s while `spawn` still runs.
3. **Stack exhaustion.** `deep` overflows the stack in its handler. The server answers -32603 for an internal error; the client's `rpc-call` signals `rpc-protocol:rpc-error`, and a `handler-bind` invokes the demo's `skip-request` restart. `list` still answers: the server keeps running. Before 0.6.0 only `error` was caught, so a `storage-condition` ended the server.
4. **Portable error handlers.** Calling an unknown method returns a peer error with code -32601. A silent peer triggers `rpc-timeout`. Calling a closed transport triggers `rpc-transport-error`. The order of the `handler-case` clauses matters because each of these conditions inherits from the next.
5. **Lifecycle and log lines (0.9.0).** `rpc-call` from a `:reader` server is refused at once and the server goes on. `rpc-notify` to a gone peer signals `stdio-rpc-peer-closed`. A failing handler leaves one `stack-log` line on standard error with the method and id, never the params.
