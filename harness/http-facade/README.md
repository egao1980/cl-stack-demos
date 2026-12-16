# HTTP facade and promises demo

`harness-demos-http-facade` shows three gaps that the [Python to Common Lisp](https://egao1980.github.io/python-to-cl/) site found, a fourth found while prosecuting http-backend-dexador#23, and the follow-ups found while fixing them. Each is fixed in the GHCR packages:

- **cl-stack-http 0.2.0** (cl-stack-http#26, #27, #28, #29)
- **event-protocol 0.3.0** (event-protocol#26, #27)
- **http-protocol 0.4.5**, **http-backend-async 0.2.29** and **http-backend-dexador 0.2.2**: `https://` proxies (http-protocol#53, demo 4)
- **http-backend-async 0.2.30**: redirects through a proxy (http-backend-async#82, demo 4)
- **cl-stack-http 0.2.1**: which proxy a session uses (cl-stack-http#34, #35, demo 4)
- **http-backend-async 0.2.31** and **http-backend-dexador 0.2.4**: the method a redirect keeps, and its kept-alive connection (http-backend-async#84, #85, demo 5)
- **http-protocol 0.6.1** and **http-backend-async 0.5.3**: one default User-Agent, request headers over session headers (http-protocol#54, demo 6)
- **http-protocol 0.7.0**, **http-backend-async 0.5.4** and **http-backend-dexador 0.2.10**: one exported `merge-headers` for session and request headers (http-protocol#82, http-backend-dexador#50, demo 6)
- **http-backend-async 0.6.0**: a blocking `send` keeps the caller's `cl+ssl:with-global-context` on the shared I/O thread (http-backend-async#123, demo 4)

Demos 1 to 3 and 5 send each request to a loopback HTTP/1.1 keep-alive origin ([`src/origin.lisp`](src/origin.lisp)); demo 4 goes through loopback proxies. The origin logs the connection number, the method, the path, the `User-Agent` and the body length of every request, so the output shows which backend sent each one and over which connection. [`demo-output.txt`](demo-output.txt) is the last run, from the version line on. The cl-repo sync and compile output before it is cut, and the home directory is shown as `~`.

## Run

```bash
cd harness/http-facade
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-http-facade")' \
  --eval '(harness-demos-http-facade:run-demos)' > demo-output.txt 2>&1
```

The demo uses no network beyond 127.0.0.1.

## What each demo shows

1. **The requests-shaped surface (#26).** Response readers, conditions, `make-http-timeout`, `make-http-retry`, `make-secret`, `reveal` and `*http-backend*` are `:EXTERNAL` in `cl-stack-http`. They are the same symbols as `http-protocol`'s, so using both packages causes no conflict. In 0.1.12 they were only inherited, so the cl-stack QUICKSTART section 3 form did not read (`SIMPLE-READER-PACKAGE-ERROR`). The demo reads that form verbatim and runs it, with the URL pointed at the origin. It also shows `http-status-error-status` on a 404 and `http-timeout-error` from `(make-http-timeout :read 0.5)` after 0.5 s.
2. **The two `:auto` orders (#27).** Blocking calls resolve to dexador and `get-async` to http-backend-async over libuv. The User-Agent column tells them apart: dexador sends its own, the async backend sends none (filed as http-protocol#54). `(with-backend (:async) (get …))` works with no `*event-backend-maker*` or event loop set by the caller; in 0.1.12 it signalled "No event loop". Blocking `:auto` calls from 4 threads all succeed. That is why blocking calls stay on dexador: event-backend-libuv's handle tables are not thread-safe yet (event-backend-libuv#31, cl-stack-http#32). A default session keeps dexador for `session-get` and sends `session-get-async` through the async backend.
3. **asyncio.run / gather / wait_for (event-protocol#26).** `run-promise` makes a loop, binds it, awaits and closes it. Three `get-async` calls, each answered 1 s late, are gathered in 1.0 s. `run-promise` returns then, although the clients' pools still hold idle keep-alive connections; event-protocol 0.2.3's `run` waited 61.9 s for those (http-backend-async#79). `gather` keeps argument order. `await` takes a promise. `:timeout` signals `await-timeout`. A rejection, here a connection refused, is re-signalled as `http-connection-error`.

4. **`https://` proxies are reached over TLS (http-protocol#53).** `HTTPS_PROXY=https://user:secret@127.0.0.1:P` (made-up credentials) is read by a trust-env session. The proxy is a loopback TLS listener ([`src/tls-proxy.lisp`](src/tls-proxy.lisp)). It logs the first octets off the socket and the head it reads inside TLS, answers CONNECT, and through the tunnel it is the origin too. The certificates in [`certs/`](certs/) come from the http-backend-async tests: a test CA whose key was not kept, a proxy certificate for 127.0.0.1 and an origin.test one. They are for this demo only.
   - **http-backend-async 0.2.29.** The first octets the proxy reads are a TLS ClientHello (`16 03 01 …`), for an `http://` origin and an `https://` one.
     - `http://` origin: the absolute-form `GET http://origin.test/demo` and `Proxy-Authorization` arrive inside TLS.
     - `https://` origin: the `CONNECT origin.test:443` and its `Proxy-Authorization` arrive inside TLS. The tunnel then starts with the origin's own ClientHello (TLS inside TLS). The origin reads `GET /demo` without `Proxy-Authorization`.
     - The credentials are never in the octets off the socket.
     - Before the fix, http-protocol 0.4.4 classed the proxy `:http`, and 0.2.28 sent all of this in plain TCP (the evidence run on http-backend-async#81).
   - **http-backend-dexador 0.2.2.** It signals `proxy-tls-unsupported` (an `unsupported-operation`, operation `:https-proxy`) before any connection, so the proxy sees nothing. The report shows the proxy URL without its userinfo. The demo also shows the `use-value` restart the backend offers. dexador dials every proxy in plain TCP, and it would redial on its own after a failed request even if it were handed a TLS stream (http-backend-dexador#38, #39).
   - The proxy hop uses the session's TLS settings. With `:verify t` and the test CA trusted, the proxy's certificate is checked against 127.0.0.1 and the origin's against origin.test. Without that CA, the request ends in `http-tls-error` after the ClientHello, and nothing is sent inside TLS.
   - **A redirect through the proxy (http-backend-async#82, 0.2.30).** Each run follows one 301 on http-backend-async. The 301 goes from `http://origin.test/a` to `https://origin.test/b` or back. The runs go through an `https://` proxy, a plain `http://` one, and a per-scheme `:proxy` table that names one of each. The session's `:proxy` names them, with no proxy variable set; until cl-stack-http 0.2.1 that `:proxy` was ignored (cl-stack-http#34), so these runs used `http_proxy` / `https_proxy`. The proxies ([`src/redirect-proxy.lisp`](src/redirect-proxy.lisp)) serve one connection at a time and play origin.test themselves. They log the head each proxy reads and the head the origin reads inside a CONNECT tunnel. The request carries made-up `:auth` (alice:made-up).
     - The `http://` hop reaches the proxy in absolute-form with `Proxy-Authorization`.
     - The `https://` hop is a CONNECT with `Proxy-Authorization`. The origin then reads `GET /b` in the tunnel, with no `Proxy-Authorization`.
     - `Authorization` is dropped after the hop to another origin (another scheme here).
     - With the per-scheme table, each hop goes to its own proxy.
     - Before the fix, 0.2.29 built the next hop with the old hop's form and headers. The tunnel to the origin got `GET https://origin.test/b` with the proxy credentials and `Authorization`. The proxy got `GET /b` without `Proxy-Authorization` and answered 400. The per-scheme table kept the first proxy. The evidence run is on http-backend-async#83.
   - **Which proxy a session uses (cl-stack-http#34, #35, 0.2.1).** `http_proxy` names one loopback proxy, and two more stand by for the session's `:proxy` and the request's. Each request is `GET http://origin.test/p`. origin.test does not resolve, so a request that goes direct fails. The output names the proxy that read each request, on dexador and on async.
     - A session `:proxy` wins over `http_proxy`, and a request `:proxy` wins over the session's, as in requests.
     - A session without `:proxy` takes `http_proxy` under `:trust-env` (the default).
     - `:trust-env nil` goes direct, unless the session has its own `:proxy`.
     - Before the fix, cl-stack-http 0.2.0 gave every request the system proxy config, and http-protocol prefers the request's proxy to the client's. So a session `:proxy` went through `http_proxy`, or direct when none was set. `:trust-env nil` still went through `http_proxy`, because http-protocol's default config reads the environment. The evidence run is on cl-stack-http#36.

5. **A redirect keeps HEAD and its connection (http-backend-async#84, #85).** The origin answers `/redirect/S` with S and `Location: /target`. Each run is one request in a new session. Sessions share the backend's connection pool, so a run can start on the connection the last one left.
   - RFC 9110 §15.4 decides the method of the hop, on both backends. HEAD stays HEAD through 301, 302 and 303, and gets no body. 301 and 302 turn only POST into GET. 303 turns anything else into GET. A 301 PUT or a 302 DELETE keeps its method, and the PUT keeps its body (`body 3 octets` at `/target`).
   - Each redirect and its `/target` come on one connection: the hop gives its kept-alive connection back to the pool and takes it again.
   - Before the fix, http-backend-async 0.2.30 made every 301/302/303 a GET, HEAD included. Both backends made a 301/302 PUT or DELETE a GET without its body. Async closed the redirect's connection before the hop, because `reset-parser` cleared the reuse flag first, so `/target` came on a second connection. The evidence runs are on http-backend-async#87 and http-backend-dexador#42.

6. **One default User-Agent on every backend (http-protocol#54).** http-protocol 0.6.0 adds `User-Agent: http-protocol/<version>` in `send` / `send-async` unless the session or the request names one; a `("User-Agent")` header (NIL value) sends none. Six cases run on dexador and on async: default, session sets, request sets, request over session, request NIL, session NIL. Both backends send what Python requests sends in each case: they merge with http-protocol's exported `merge-headers` (0.7.0, http-protocol#82), and the demo prints one call of it. Before http-backend-dexador 0.2.10, dexador kept the session value over the request's and sent its own `Dexador/…` when User-Agent was NIL (http-backend-dexador#50). Failure path: with `*default-user-agent*` NIL, `/needs-ua` answers 403 (as GitHub's REST API does), `raise-for-status` signals `http-client-error`, and a handler invokes the demo's `use-user-agent` restart, which retries with a User-Agent and gets 200.

7. **Optional HTTP systems (http-protocol 0.7.3).** `http-protocol:try-load-http-system` returns true for the loaded HTTP protocol and false for a missing backend. Backends can use the result to choose a fallback. The loader shares a lock with content-coding probes. Only pass trusted system names.

## Notes

- The `.asd` depends on plain `"event-protocol"`, not on `(:version … "0.3.0")`. With the local client (cl-oci 0.27.34), that pin failed in the client image ("installed … but below the required 0.3.0", the shape of cl-repository#180). The version line at the top of the output shows what the image loaded.
- `cl-stack-http`, `http-backend-async` and `http-backend-dexador` are pinned to 0.2.1, 0.6.0 and 0.2.10, and http-protocol to 0.7.0. Without a pin, `cl-repo run` keeps an older version it already installed, and demos 4 and 5 then show the old bugs. The http-backend-dexador pin used to pull `uiop:3.1.1` and get 403. Since cl-repository#171 was fixed it installs (client 0.27.37).
- The demo 4 run "test CA trusted" answers 200 again on http-backend-async 0.6.0. On 0.5.3 and 0.5.4 it ended in `tls-verify-error`: a blocking `send` runs on the shared I/O thread, which did not see the demo's `cl+ssl:with-global-context` (http-backend-async#123). 0.6.0 carries the caller's context with the request.
