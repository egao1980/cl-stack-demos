# HTTP client policy (http-protocol 0.11.0)

The [demo](src/demo.lisp) sends requests through `http:get` to an in-memory
backend that records what a wire backend would write. Everything
http-protocol does before a backend sees a request runs for real:

1. `http://alice:s%3Acret@host/` goes out without the userinfo and with
   `Authorization: Basic …` (percent-decoded), as requests and httpx do.
2. A header value with CR LF is refused (`http-protocol-error`) before the
   backend gets the request; the report names the header, not the value.
3. `parse-cache-control` and `response-freshness`: max-age 300 with Age 120
   is fresh for 180 seconds; no-store is 0.
4. A cancel token on a backend that cannot honour one: `unsupported-operation`,
   then the demo's `send-without-token` restart sends it without the token.
5. `http2-prior-knowledge-p` (h2c only for a forced `:http/2` on `http://`),
   and `http:with-client` closing its client through `backend-close-client`.

From this directory run

```sh
cl-repo run -- sbcl --non-interactive --no-userinit \
  --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-http-client-policy")' \
  --eval '(harness-demos-http-client-policy:run-demos)'
```

See the [captured output](demo-output.txt).
