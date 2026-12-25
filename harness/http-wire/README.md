# HTTP/1.1 wire codec (server side)

The [demo](src/demo.lisp) uses the http-protocol 0.12.0 wire codec
(http-protocol#108), what a server backend needs on its own sockets.

- Two pipelined requests on one connection: a chunked POST (chunk extension,
  trailer) and a `Content-Length` PUT. Each body stream stops at its end, so
  the next head reads from the same stream; then a clean EOF gives NIL.
- Refused heads: no Host, obs-fold, `HTTP/2.0`, a head over the limit, both
  framing headers, a chunked body cut short. Each is an `http-request-error`
  subclass; `request-error-status` is the status to answer (400, 505, 431).
  The reports never show header values. The codec has no restarts: a refused
  request is answered and the connection closed.
- A response: `write-response-head` plus a chunked body with a trailer. `close`
  on the body ends it and leaves the connection stream open. A header value
  with CR LF is refused before any octet is written.

Requests stay in memory; responses go to a temporary file.

From this directory run

```sh
cl-repo run -- sbcl --non-interactive --no-userinit \
  --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-http-wire")' \
  --eval '(harness-demos-http-wire:run-demos)'
```

See the [captured output](demo-output.txt).
