# MCP: a tool that knows its client

`harness-demos-mcp-client-info` uses **mcp-protocol 0.13.1** ([#39](https://github.com/egao1980/mcp-protocol/issues/39), [#45](https://github.com/egao1980/mcp-protocol/issues/45), [#46](https://github.com/egao1980/mcp-protocol/issues/46), [#47](https://github.com/egao1980/mcp-protocol/issues/47), [#50](https://github.com/egao1980/mcp-protocol/issues/50)) and **mcp-backend-stdio 0.7.0** from GHCR. Server and client run in one image over in-memory pipes. Everything is in [`src/demo.lisp`](src/demo.lisp); [`demo-output.txt`](demo-output.txt) is the last run.

## Run

```bash
cd harness/mcp-client-info
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-mcp-client-info")' \
  --eval '(harness-demos-mcp-client-info:run-demos)' > demo-output.txt 2>&1
```

SBCL and `cl-repo`; no model or network. A second or two. `run-demos` returns `T` when every check passes.

## What each section shows

1. **Who is calling, and can I ask?** `delete-notes` reads the client's name (`mcp-session-client-info`) and asks before it deletes, if `(mcp-client-can-p "elicitation")`. The same tool serves a 2025-11-25 client, which gets a request, and a 2026-07-28 client, which gets an input request in the result. A client without a handler is not asked.
2. **Log messages.** A 2026-07-28 client gets what its `:log-level` asks for: nothing, warnings, or all.
3. **Traces.** Client and server each record a span named `tools/call sync`. With `:trace-context t` the server's span is a child of the client's. A failed tool has `error.type` = `tool_error` and no text.
4. **Failure path.** In one image nobody answers the question: an `mcp-error` that names it. With a handler, the `provide-input` restart gives the answer and the tool goes on.
