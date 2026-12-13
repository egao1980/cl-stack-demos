# MCP over stdio: requests at once

`harness-demos-mcp-stdio-concurrent` uses **mcp-backend-stdio 0.4.0** ([egao1980/mcp-backend-stdio#10](https://github.com/egao1980/mcp-backend-stdio/issues/10)) on **rpc-backend-stdio 0.6.1** ([#24](https://github.com/egao1980/rpc-backend-stdio/issues/24)) from GHCR. `mcp-serve` now runs each request on a thread of its own, so a slow `tools/call` no longer holds the others. A demo server with four tools runs in a thread over rpc-backend-stdio's in-memory pipes; the client is mcp-backend-stdio's own (`mcp-connect :input … :output …`, 2025-11-25 `initialize`). Everything is in [`src/demo.lisp`](src/demo.lisp); [`demo-output.txt`](demo-output.txt) is the last run.

## Run

```bash
cd harness/mcp-stdio-concurrent
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-mcp-stdio-concurrent")' \
  --eval '(harness-demos-mcp-stdio-concurrent:run-demos)' > demo-output.txt 2>&1
```

SBCL and `cl-repo`; no model, network or git. About 10 s. `run-demos` returns `T` when every check passes.

## What each section shows

Times are ms since the section started; each line names the thread it came from where that matters.

1. **`:dispatch :concurrent` (the default).** `slow` (2 s, a log line every 0.5 s) starts on a client thread; 0.2 s later `tools/list` and `fast` are answered at once, while `slow`'s log lines keep coming. `slow` finishes at about 2 s.
2. **`:dispatch :reader` (the 0.3 loop).** The same calls: `tools/list` and `fast` wait until `slow` is done.
3. **Cancel.** `call-tool slow :timeout 0.7` signals `mcp-timeout` (-32001) and sends `notifications/cancelled`. The server's `mcp-cancel` runs on the dispatcher thread while `slow` runs; `slow` sees its own id (`*stdio-rpc-request-id*`) and stops.
4. **Failure path.** Tool `deep` exhausts the control stack. The server answers -32603 and goes on. On the client the error comes with `RETRY` and `USE-VALUE` restarts (mcp-protocol's `with-mcp-restarts`); the demo picks `USE-VALUE` with a fallback result, then `fast` still answers.
5. **`:bindings`.** Handler threads do not see the serving thread's `let` bindings, apart from the standard streams. `:bindings '(*project*)` carries `*project*` over.

Not shown here, covered by mcp-backend-stdio's tests: `initialize` as a barrier for pipelined requests, progress lines from four handler threads at once.
