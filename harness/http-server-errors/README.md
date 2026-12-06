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

## Notes

- The `fd:10 Connected, using HTTP2-CONNECT-CONNECTION …` / `Disconnected …` lines and the `detached server named HTTP/2 server on …: starting` lines come from the `http2` library's own connection log, which goes to stdout. One Connected / Disconnected pair per section 4 to 6 shows that the reset request and the next `GET /ok` used one connection. The `Debug data: done.` is the demo client's `GOAWAY`.
- `http2-server-log`, where the HTTP/2 backend writes app errors, is not exported and `serve` takes no `:log`: the demo sets it with `::`. Filed as [http-server-protocol#25](https://github.com/egao1980/http-server-protocol/issues/25), with the stdout connection log.
- The HTTP/2 client calls three internal `http2` functions (`get-result`, `present-result`, `get-code`) to read a finished stream and an `RST_STREAM` code; the rest is its exported client API.
