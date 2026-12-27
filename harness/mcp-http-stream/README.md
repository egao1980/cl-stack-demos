# MCP over HTTP: streaming both ways, sessions, principals, parameter headers

`harness-demos-mcp-http-stream` uses **mcp-backend-streamable-http 0.12.0** from GHCR. Sections 1 to 4 are the client ([#11](https://github.com/egao1980/mcp-backend-streamable-http/issues/11)) against small hand-written servers, 5 to 8 a real `mcp-serve` ([#32](https://github.com/egao1980/mcp-backend-streamable-http/issues/32), [#37](https://github.com/egao1980/mcp-backend-streamable-http/issues/37), [#38](https://github.com/egao1980/mcp-backend-streamable-http/issues/38), [#41](https://github.com/egao1980/mcp-backend-streamable-http/issues/41), [#46](https://github.com/egao1980/mcp-backend-streamable-http/issues/46)). Everything is on loopback, on http-server-backend-async; the client is mcp-protocol's `mcp-connect` over http-backend-async × libuv. Code: [`src/demo.lisp`](src/demo.lisp). Last run: [`demo-output.txt`](demo-output.txt).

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
5. **The server streams.** A tool sends three `send-progress` messages, 0.2 s apart. Each reaches the client's `:progress-handler` when it is sent, well before the result.
6. **Principals and sessions.** `:authenticate` builds a fresh claims table per request; `:principal-test` compares the subjects, so ann keeps her session and bob, who has her session id, gets 404; the log warns of it once (0.11.1). `rpc-close` ends the session on the server, whose `mcp-session-ended` method runs.
7. **Tool parameters in headers.** `region` is marked with `x-mcp-header`; the client sends `Mcp-Param-Region`, in Base64 for `Köln`. An `:authenticate` function that reads headers only stands for the gateway.
8. **A client that hangs up.** The tool works for two seconds and looks at `mcp-request-cancelled-p`. When the client closes its connection, a 2026-07-28 request is cancelled within 0.2 s. A 2025-11-25 request goes on, as that version asks.

The `INFO` and `WARN MCP-BACKEND-STREAMABLE-HTTP` lines in the output are the backend's own log (log-protocol).
