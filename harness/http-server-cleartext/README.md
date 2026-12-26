# HTTP server demo: cleartext HTTP/2, spans, read timeout, TLS resumption

`harness-demos-http-server-cleartext` shows what came with http-server-protocol 0.13.0 and http-server-backend-http2 0.12:

- `serve` on the HTTP/2 backend without `:ssl-cert` / `:ssl-key` is a cleartext listener; HTTP/2 with prior knowledge and HTTP/1.1 share the port ([#97](https://github.com/egao1980/http-server-protocol/issues/97)).
- One `http.server.request` span per request, open while the app runs, and one log line for an app error with the same trace id ([#128](https://github.com/egao1980/http-server-protocol/issues/128)).
- `:read-timeout`: a client that stops in the middle of an HTTP/2 request body is let go ([#62](https://github.com/egao1980/http-server-protocol/issues/62)). Over HTTP/1.1 such a request ends too, but as a 500 ([#132](https://github.com/egao1980/http-server-protocol/issues/132)).
- With client certificates required, a client that comes back with its saved TLS session is served ([#112](https://github.com/egao1980/http-server-protocol/issues/112)).

[`demo-output.txt`](demo-output.txt) is the last run, from the version lines on.

## Run

Needs `curl` with HTTP/2 and the `openssl` command. Loopback only; the certificates are made for the run and deleted.

```bash
cd harness/http-server-cleartext
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-http-server-cleartext")' \
  --eval '(harness-demos-http-server-cleartext:run-demos)'
```
