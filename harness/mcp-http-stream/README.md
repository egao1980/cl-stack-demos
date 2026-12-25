# MCP over HTTP: SSE as it arrives, GET stream, legacy HTTP+SSE

`harness-demos-mcp-http-stream` uses **mcp-backend-streamable-http 0.8.0** ([#11](https://github.com/egao1980/mcp-backend-streamable-http/issues/11)) from GHCR. Three small MCP servers on loopback, Clack apps on http-server-backend-async. The client is mcp-protocol's `mcp-connect` over http-backend-async × libuv. Code: [`src/demo.lisp`](src/demo.lisp). Last run: [`demo-output.txt`](demo-output.txt).

## Run

```bash
cd harness/mcp-http-stream
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-mcp-http-stream")' \
  --eval '(uiop:quit (if (harness-demos-mcp-http-stream:run-demos) 0 1))' > demo-output.txt 2>&1
```

You need SBCL and `cl-repo`. No network beyond loopback. `run-demos` returns `T` when every check passes.

## What each section shows

1. **A server request inside a POST stream.** The `scan` tool sends a log notification and a `roots/list` request in its SSE answer, then waits for the client's answer before it writes the result. The client routes each event as it arrives and POSTs the roots at once, so the call returns in milliseconds with `scanned file:///home/demo/project`.
2. **The GET stream.** `open-server-stream` opens the server's stream: a `tools/list_changed` reaches `:on-tools-changed`, a `ping` is answered by POST. `close-server-stream` returns at once while the server still holds the stream. A server that answers GET with 405 gives NIL.
3. **Legacy HTTP+SSE (2024-11-05).** POST `/` is 405, the GET probe gets an `endpoint` event, and `transport-kind` is `:sse`. `tools/list` and `tools/call` go to `/messages?sessionId=…` and their responses come back on the GET stream. `rpc-protocol:rpc-close` closes it.
4. **The failure path.** A server that answers 405 to everything and sends no endpoint signals `mcp-transport-unsupported` (an `mcp-error`, status 405, transport `:sse`). A `handler-bind` invokes the demo's `use-url` restart with the legacy server's URL, and `echo` answers there.
