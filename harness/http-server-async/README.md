# Async HTTP server backend demo

`harness-demos-http-server-async` shows **http-server-backend-async 0.1.0** ([#49](https://github.com/egao1980/http-server-protocol/issues/49), [PR #100](https://github.com/egao1980/http-server-protocol/pull/100)): the first-party HTTP/1.1 backend of http-server-protocol. It listens with io-socket, runs one task per connection on event-backend-libuv, and reads and writes the wire through the http-protocol 0.12.0 codec.

```lisp
(srv:serve #'app :backend (http-server-backend-async:make-async-backend) :port 0)
```

One Clack app ([`src/demo.lisp`](src/demo.lisp), `demo-app`) is served on 127.0.0.1. Requests come from the stack client (`http:request` on http-backend-async) and from a raw io-socket client that prints the reply octets with CR LF shown as `\r\n` and says whether the server closed the connection.

[`demo-output.txt`](demo-output.txt) is the last run, from the version line on; the cl-repo sync and compile output before it is cut.

## Run

```bash
cd harness/http-server-async
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-http-server-async")' \
  --eval '(uiop:quit (if (harness-demos-http-server-async:run-demos) 0 1))' > demo-output.txt 2>&1
```

Needs the `openssl` CLI for the throwaway certificate. No network beyond 127.0.0.1.

## What each demo shows

1. **serve on port 0.** The server reports the port the OS chose. GET, a POST body echoed back, the env (`:url-scheme`, `:server-protocol`, `:request-uri`, `:query-string`), a 404.
2. **Keep-alive and pipelining.** Three requests in one write on one connection get three replies in order; the last asks to close. A chunked request body reaches the app as `:raw-body` with `:content-length` NIL. HTTP/1.0 closes after its reply.
3. **Streaming.** A function response: each `writer` call goes out as a chunk, `:close t` writes the last chunk.
4. **Error rules.** An app error before the head is one 500 and the connection serves the next request. An app error after the head ends the connection with no last chunk, so a cut body cannot pass for a whole one. Both go to the server log. Bad framing (Content-Length with Transfer-Encoding, two Content-Length fields, no Host, an HTTP/2 preface) is a 400 / 505 with `Connection: close`, and the app never runs.
5. **The worker cap.** With `:max-workers 1` a second client waits in the listen backlog until the first is done (0.6 s, then 1.2 s). With the default 100 both finish at 0.6 s.
6. **TLS.** `:ssl-cert` / `:ssl-key` with a throwaway self-signed certificate. HTTPS through the stack client (`:verify nil`). Plain HTTP on the TLS port gets no reply and one log line. `:ssl-cert` without `:ssl-key` is refused with `http-server-start-error` before anything binds.
7. **Soft stop and restart.** `(stop s :soft t)` while a request runs: the reply still arrives. `start` binds the same port again.
8. **Bind failure: condition and restart.** SERVE on a port another async server holds signals `http-server-bind-error`. The demo's `serve-on` offers a `use-other-port` restart; a `handler-bind` invokes it with port 0 and the second server answers.
9. **A client that stops reading.** `:write-timeout 1` (0.7.0, default 20 s): a client that asks for 32 MiB and reads nothing holds the only worker until the timeout drops it; then the waiting client is served. The log has one line.

Last run: 16 checks, 0 mismatches.

## Notes

- The `WARNING` / `STYLE-WARNING` lines in section 6 come from http-backend-async loading `http2` at run time for its first HTTPS request ([http-backend-async#184](https://github.com/egao1980/http-backend-async/issues/184)). The server side does not use http2.
- 0.1.0 leaves `:remote-addr` / `:remote-port` NIL ([io-protocol#82](https://github.com/egao1980/io-protocol/issues/82)) and passes `:path-info` undecoded ([#98](https://github.com/egao1980/http-server-protocol/issues/98)). Hunchentoot stays the default backend for now ([#99](https://github.com/egao1980/http-server-protocol/issues/99)).
