# HTTP request telemetry demo

`harness-demos-http-telemetry` shows what **http-protocol 0.14.0 and 0.15.0** add: spans and log lines per request, one retry loop for every backend, request cookies that stay out of the session, and the server-side parsers.

The client is http-backend-async. The origin ([`src/origin.lisp`](src/origin.lisp)) is a loopback listener that reads its requests with `parse-request-target`, `parse-entity-tags`, `entity-tag-match-p`, `parse-byte-ranges` and `resolve-byte-range`. [`demo-output.txt`](demo-output.txt) is the last run.

## Run

```bash
cd harness/http-telemetry
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-http-telemetry")' \
  --eval '(harness-demos-http-telemetry:run-demos)' > demo-output.txt 2>&1
```

## What it shows

1. **A retried request.** 503, then 200: one client span under the caller's span, an `http.retry` event, and a child span per attempt, though the attempts run on the backend's I/O thread. The token in the query string is in no span and no log line.
2. **A failure.** Nobody listens: a warning line, an `http-connection-error`, and the caller's restart `use-mirror`.
3. **`*http-telemetry*` NIL:** no span and no log line, for an exporter that sends its data over http-protocol.
4. **Cookies.** `:cookies` of one request go out once. The server's `Set-Cookie` stays in the client's jar.
5. **Conditional and range requests** as the origin answers them: 304, 206, 416, and an unknown range unit that is ignored.

The attempts log at debug on the I/O thread, where the demo's binding of `*log-level*` does not reach. A level set globally shows them too.
