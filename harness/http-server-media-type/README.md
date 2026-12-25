# HTTP server request media type demo

`harness-demos-http-server-media-type` shows the request media type check from [http-server-protocol#64](https://github.com/egao1980/http-server-protocol/issues/64) (http-server-protocol 0.10.0):

- `(request-media-type-p env pattern)`: the env's `:content-type` against a pattern, through mime-protocol. The body is not read.
- `:require-type pattern` on `request-body-text` / `request-body-octets`: a mismatch signals `request-body-unsupported-media-type` (a `request-body-error`, status 415) before the body is read. Restart `continue` reads it anyway.
- The transports that dropped their own copy of the check: rpc-backend-http 0.3.1 and mcp-backend-streamable-http 0.6.0 (rpc-backend-sse 0.3.1 too, not shown).

[`demo-output.txt`](demo-output.txt) is the last run, from the version lines on.

## Run

```bash
cd harness/http-server-media-type
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-http-server-media-type")' \
  --eval '(harness-demos-http-server-media-type:run-demos)'
```

Servers are Hunchentoot on 127.0.0.1 with port 0; the client is http-backend-async on event-backend-libuv. No network beyond loopback.

## What each section shows

1. **`request-media-type-p`**: a table of Content-Type values and patterns. Case-insensitive, request parameters ignored, pattern parameters must match, `type/*` and `*/*`, no `+json` suffix match. Empty, unparsable or missing → no.
2. **The condition**: a JSON body is read; a `text/plain` one signals before reading. Its report, status, `request-body-expected-media-type`, `request-body-content-type`, and the 415 reply from `request-body-error-response`. A request with no Content-Type gets the same. A `handler-bind` that calls `continue` reads the `text/plain` body anyway (the failure path with its restart).
3. **Over the wire**: a plain Clack app (`POST /notes`) served by Hunchentoot. JSON → 201; `text/plain` and a form body → 415. The Content-Type values the server saw are printed.
4. **The transports**: `rpc-backend-http:make-rpc-app` and `mcp-backend-streamable-http:make-mcp-app` answer 200 to JSON and 415 to `text/plain`; the rpc-backend-http client (`rpc-call`) still works, since it sends `application/json`.

The last line counts the self-checks; last run: 26 checks, 0 mismatches.
