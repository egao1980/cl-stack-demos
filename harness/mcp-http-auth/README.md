# MCP over HTTP with bearer tokens

`harness-demos-mcp-http-auth` uses **mcp-backend-streamable-http 0.11.1** ([#27](https://github.com/egao1980/mcp-backend-streamable-http/issues/27), [#26](https://github.com/egao1980/mcp-backend-streamable-http/issues/26)) from GHCR. One MCP server on loopback stands in for a LAN service with one token per machine. `mcp-serve :authenticate (bearer-authenticator tokens)` turns the token into a principal, and the tools read it as `rpc-protocol:*rpc-principal*`. No HTTP server backend is bound, so `mcp-serve` runs on http-server-backend-async. The clients are mcp-protocol's streamable HTTP client over http-backend-async × libuv. Sessions need a secrets backend for their ids: crypto-backend-ironclad. Code: [`src/demo.lisp`](src/demo.lisp). Last run: [`demo-output.txt`](demo-output.txt).

## Run

```bash
cd harness/mcp-http-auth
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-mcp-http-auth")' \
  --eval '(harness-demos-mcp-http-auth:run-demos)' > demo-output.txt 2>&1
```

You need SBCL and `cl-repo`. No network beyond loopback. `run-demos` returns `T` when every check passes.

## What each section shows

0. **The default server backend.** With `http-server-protocol:*http-server-backend*` NIL, `mcp-serve` returns an `http-server-backend-async:async-server` (`:port 0`, then `server-port`).
1. **Principals.** The `mac` and `win` tokens call `whoami` and get their own names. A `note` tool keeps each machine's notes apart, keyed by the principal.
2. **Refused callers.** No header, a wrong token, and a wrong token with a body that is not JSON: each is 401 with `WWW-Authenticate: Bearer`. The last shows the token is checked before the body is read (no 415 or 400).
3. **Sessions belong to their principal.** `win` sending `mac`'s `Mcp-Session-Id` gets 404, as for an unknown id. The server's log warns once that a principal did not match (0.11.1). `mac` still uses it.
4. **The failure path.** A client with no token signals `mcp-protocol:mcp-error` ("HTTP 401 …"). A `handler-bind` invokes the demo's `use-token` restart, which connects again with the `mac` token, and `whoami` answers `you are mac`.
