# HTTP server response errors demo

`harness-demos-http-server-errors` shows the http-server-protocol **response-error contract** ([README "Response errors"](https://github.com/egao1980/http-server-protocol#response-errors)) on all three backends side by side:

- **http-server-protocol 0.3.0** (one package line per system, #13, PR #21)
- **http-server-backend-hunchentoot 0.2.0**: own Clack response writer, bad chunks abort (#16, #18, PRs #17, #22); quiet stop (#20)
- **http-server-backend-woo 0.4.0**: the contract on Woo (#19, PR #22)
- **http-server-backend-http2 0.4.0**: the contract on HTTP/2 with `RST_STREAM` (#19, PR #22)

One Clack app ([`src/demo.lisp`](src/demo.lisp), `contract-app`) is served by Hunchentoot, Woo and the HTTP/2 backend on 127.0.0.1. Real loopback clients ([`src/clients.lisp`](src/clients.lisp)) send each request:

- HTTP/1.1 (Hunchentoot, Woo): a raw socket client. It prints the body bytes with CR LF shown as `\r\n`, so the chunk framing and the missing 0-length chunk are visible. It also says whether the server closed the connection.
- HTTP/2: the zellerin `http2` client over TLS (ALPN `h2`) with a throwaway self-signed certificate made by the `openssl` CLI, as the repo's tests do. It reports `END_STREAM` (a complete response) or the `RST_STREAM` error code.

Each backend writes its errors to a string stream that the demo reads after every request, so the output shows how often each error was logged. [`demo-output.txt`](demo-output.txt) is the last run, from the version line on; the cl-repo sync and compile output before it is cut.

## Run

```bash
cd harness/http-server-errors
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-http-server-errors")' \
  --eval '(harness-demos-http-server-errors:run-demos)' > demo-output.txt 2>&1
```

Needs libev for Woo (Homebrew `libev` on macOS) and the `openssl` CLI. No network beyond 127.0.0.1.

## What each demo shows

1. **Three servers, one app.** Ports and clients.
2. **`GET /ok`**: a streaming body (`"partial "`, then `"done"` with `:close t`). HTTP/1.1 ends with the 0-length chunk `0\r\n\r\n` and keeps the connection open; HTTP/2 ends with `END_STREAM`.
3. **`GET /early`**: the app fails before calling the responder. One `500`, one status line, logged once.
4. **`GET /late`**: the head and `"partial "` are out, then the app signals. HTTP/1.1: `8\r\npartial \r\n` and then the server closes the connection, with no terminating chunk and no second status line. HTTP/2: `RST_STREAM INTERNAL_ERROR` on that stream, then a `GET /ok` on the **same TLS connection** gets `200` and `END_STREAM`. Logged once; the log entry is printed.
5. **`GET /late-length`**: the same with `Content-Length: 20` in the head. Hunchentoot sends `Content-Length: 20`, 8 body bytes, then closes: the body stays short. Woo streams every body chunked and drops the app's `Content-Length` (Woo's own `handle-normal-response`), so there the abort shows as a missing last chunk. HTTP/2: `RST_STREAM`, connection reused.
6. **`GET /bad-chunk`**: `(funcall w 42)` after the head is an app error at that point (#18): same as a late failure on all three. The logged entry is the `TYPE-ERROR`.
7. **`GET /bad-list`**: the list body `("ok" 42)` fails before the head: `500`. Hunchentoot and HTTP/2 send `Internal Server Error`; Woo's own 500 has an empty body.
8. **`GET /empty-503`**: `(503 (:retry-after "1") ())`. `Content-Length: 0` and an empty body on all three, no HTML error page.
9. **Start, then stop at once**, 10 times per backend (#20): no `Wake-for-shutdown connect failed` in the log, no other log lines, no warnings, and the port no longer accepts connections after `stop`.
10. **The backend x case table.** Each cell is `ok` when the observed reply matches the README contract, `FAIL` when not. Last run: all cells `ok`.
11. **A request body that stops arriving** (http-server-protocol 0.14.0, #132): the client sends 3 of 10 octets and waits; the read timeout is 1 s. An app that does nothing about it gets `408` from the server, an app that handles `request-body-timeout` sends its own answer. Hunchentoot (`:read-timeout`, new), async, and HTTP/1.1 on the HTTP/2 backend's cleartext listener.
12. **The host the app gets** (#134, #108): `:server-name` is the name asked for, `:server-port` the listener's, whatever the Host field says. An absolute-form target replaces the Host field, a bad Host is `400`. Over HTTP/2 `host` comes from `:authority`.

## Notes

- The `http2` library writes its own connection log to `:log` too (`fd:10 Connected …`, `detached server …: starting`). The demo leaves those lines out before it looks at the backend's.
- Every backend takes `:log` in `serve`; the lines are log-protocol's, with peer, method, target and span ids (http-server-protocol 0.13.0).
- The HTTP/2 client calls three internal `http2` functions (`get-result`, `present-result`, `get-code`) to read a finished stream and an `RST_STREAM` code; the rest is its exported client API.
