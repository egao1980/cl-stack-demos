# rpc-backend-stdio concurrent serve demo (0.6.0)

`harness-demos-rpc-stdio-serve` runs **rpc-backend-stdio 0.6.0** ([egao1980/rpc-backend-stdio#22](https://github.com/egao1980/rpc-backend-stdio/issues/22)) from GHCR. A server and a client talk newline JSON-RPC over in-memory pipes. The server's handler stands in for lisp-mcp: `spawn` takes 2 s (`repl-spawn`), `list` answers at once (`repl-list`), `deep` recurses until the stack runs out.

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
3. **Stack exhaustion.** `deep` overflows the stack in its handler. The server answers -32603 with SBCL's "Control stack exhausted" text; the client's `rpc-call` signals `rpc-protocol:rpc-error`, and a `handler-bind` invokes the demo's `skip-request` restart. `list` still answers: the server keeps running. Before 0.6.0 only `error` was caught, so a `storage-condition` ended the server.
