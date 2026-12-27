# One trace over two services and a child process

`harness-demos-trace-propagation` uses **telemetry-protocol 0.9.0** ([#9](https://github.com/egao1980/telemetry-protocol/issues/9)), **http-protocol 0.16.0** ([#135](https://github.com/egao1980/http-protocol/issues/135)) and **http-server-protocol 0.17.0** ([#150](https://github.com/egao1980/http-server-protocol/issues/150)) from GHCR. A "shop" calls a "stock" service over HTTP on loopback; each has its own span recorder. Code: [`src/demo.lisp`](src/demo.lisp). Last run: [`demo-output.txt`](demo-output.txt).

```bash
cd harness/trace-propagation
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-trace-propagation")' \
  --eval '(uiop:quit (if (harness-demos-trace-propagation:run-demos) 0 1))'
```

You need SBCL, `cl-repo` and `sh`. No network beyond loopback.

1. **One trace.** `inject-trace-context` gives the `traceparent` header, `extract-trace-context` the parent for the receiver's span. Both recorders show the same trace id. The two `GET` spans are the HTTP client's own. The server's `http.server.request` span has a trace of its own, because it trusts nobody by default (see 6).
2. **Baggage only by choice.** The scoped attributes hold a tenant, a user and an API key. Nothing is sent by itself. With `:baggage '("tenant.id" "api_key")` the tenant arrives, percent-encoded; the secret key is left out though it was named.
3. **Headers from outside.** The trace id, the not-sampled flag and `tracestate` go on. A malformed `traceparent` starts a new trace.
4. **A child process** reads `TRACEPARENT` from its environment.
5. **No telemetry set up.** The no-op backend sends no header, because nobody has its spans.
6. **The HTTP client and server do it themselves.** `:trace-context '("127.0.0.1")` on the client sends the header to that host, `:trust-trace-context` on the server continues the trace. Both are off by default, and the demo shows that too. `request-baggage` gives what the client claims.
