# Middleware ops demo: /metrics, health checks and rate limits

`harness-demos-middleware-ops` shows two new middleware-protocol mixin libraries from GHCR:

- **middleware-metrics 0.1.1** ([middleware-protocol#7](https://github.com/egao1980/middleware-protocol/issues/7); 0.1.1: the README stack puts `health-handler` outside `metrics-handler`, the order this demo uses, [middleware-metrics#2](https://github.com/egao1980/middleware-metrics/issues/2)): `metrics-handler` records each request's duration into a telemetry-protocol aggregating backend and serves `/metrics`; `health-handler` serves `/healthz` and `/readyz`.
- **middleware-rate-limit 0.1.1** ([middleware-protocol#5](https://github.com/egao1980/middleware-protocol/issues/5); 0.1.1: a full burst at one instant admits all N, [middleware-rate-limit#2](https://github.com/egao1980/middleware-rate-limit/issues/2)): `rate-limit-handler`, token buckets (GCRA) on cache-protocol, limits and refusals decided on policy-protocol, 429 with `Retry-After`.

Two loopback Hunchentoot servers (http-server-protocol 0.4.0, hunchentoot backend 0.3.0), hit over real HTTP by http-backend-async 0.4.0 on event-backend-libuv 0.2.7:

```lisp
;; ops server, 127.0.0.1:18521
(make-handler '(health-handler metrics-handler error-handler demo-router clack-handler) …)
;; rate server, 127.0.0.1:18522
(make-handler '(metrics-handler demo-router rate-limit-handler clack-handler)
              :metrics-path nil :rate-limit '(3 2) :rate-limit-key #'api-key
              :rate-limit-policy 'demo-limits)
```

Both `metrics-handler`s record into one backend, so the ops server's `/metrics` also shows the rate server's 429s. `demo-router` is the demo's stand-in for a router: it sets the request property `:route` to the matched template (`/users/{id}`, …). Each server's Clack app runs inside a `handler-bind` that logs `health-check-failed` and `rate-limited` and answers `rate-limit-state-error` with `continue`.

[`demo-output.txt`](demo-output.txt) is the last run, from the version line on. The cl-repo sync and compile output before it is cut.

## Run

```bash
cd harness/middleware-ops
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-middleware-ops")' \
  --eval '(harness-demos-middleware-ops:run-demos)' > demo-output.txt 2>&1
```

Section 9 needs [uv](https://docs.astral.sh/uv/) on `PATH` (`uv run --no-project --with prometheus-client==0.26.0 python -I python/prom_check.py <url>`); without it the section prints a note. A run takes about 10 s once the packages are in place (it sleeps about 3 s for the refill). Network: 127.0.0.1 only. `run-demos` returns true when every check passes.

## What each section shows

1. **The stacks.** Both handler compositions, the accessors' values (metrics path and buckets, health paths and checks, the rate limit and its store).
2. **/metrics.** Eight requests (three `/users/N`, GET and POST `/items/7`, `/slow` sleeping 0.15 s, `/boom` raising an error that `error-handler` maps to 500, an unrouted 404). The text 0.0.4 scrape: `Content-Type`, `Cache-Control: no-store`, the `_count` line per method / status / route. The three `/users/N` paths are one series, the 404 has no `http_route` label, the 500 is counted (metrics outside error-handler), `/slow` lands between the 0.1 and 0.25 buckets. The app's own counter on the same backend shows up too. Then `Accept: application/openmetrics-text`: the OpenMetrics content type, `# UNIT`, `# EOF`. `/metrics` requests are not recorded.
3. **/healthz and /readyz.** All up: 200 / 200. The `db` readiness check returns NIL: `/readyz` 503 with `[-]db failed`, `/healthz` still 200. A liveness check registered with `register-health-check` signals an error: both 503, the error's text in the body, no 500. Each failure is seen as `health-check-failed` (name, kind, cause) by the server's `handler-bind`. `run-health-checks` in process. Then recovery: the check replaced in place, `unregister-health-check`, both 200 again. Last, the ops `/metrics` request total is the same before and after the 8 probes: `health-handler` is outermost, so probes are not recorded.
4. **Rate limits.** `(3 2)`: four quick requests with `X-Api-Key alice` → 200 200 200 429, with `RateLimit-Limit/Remaining/Reset/Policy` on every answer and `Retry-After: 1` on the 429. Bob's key and a keyless request (client address) have their own buckets. Refill on the real clock: after 0.7 s one token is back; after 2.1 s the bucket is full. `rate-limited` seen by `handler-bind` for each refusal.
5. **A policy layer.** `demo-limits` (defpolicy) adds `(limit 1 5)` on route `/login` and forbids key `mallory`. `/login` gets `RateLimit-Policy: 3;w=2, 1;w=5`, the second call 429 with `Retry-After: 5`; `explain-rate-limit` names the rule, the layer, the limit and the policy-protocol explanation. Mallory: 429 from rule `banned-key` in layer `demo-limits`, no `Retry-After` (no bucket was empty). `check-rate-limit` in process for an allowed request, and its `rate-limit-headers`.
6. **`rate-limit-state-error`.** Junk put into the cache-protocol store under a bucket's key; the request signals the error, the server's `handler-bind` invokes `continue`, the request goes on from a full bucket.
7. **One instant, then threads.** At a fixed clock a full bucket admits all N: `(3 2)` 3, `(4 2)` 4, `(7 3)` 7. 0.1.0 admitted N-1 when SECONDS/N was not a whole number of µs (`(3 2)` admitted 2, middleware-rate-limit#2); 0.1.1 keeps the TAT in 1/N µs ticks. Then 8 client threads, each with its own client and libuv loop, send 40 requests at one key while the server's clock is frozen: the number admitted equals the one-thread count, the rest 429. No over-admission under contention. All threads join cleanly ([cl-stack#643](https://github.com/egao1980/cl-stack/issues/643) did not show up here).
8. **429s on /metrics.** The rate server's 200s and 429s per route, on the ops server's scrape. `demo-router` sits outside `rate-limit-handler`, so 429s keep the route label.
9. **prometheus_client.** [`python/prom_check.py`](python/prom_check.py) scrapes `/metrics` in both formats with urllib, parses them with prometheus_client 0.26.0 (`parser.text_string_to_metric_families` and the strict OpenMetrics parser), checks both agree and every histogram series is whole (cumulative buckets, `+Inf` = `_count`), and prints the request counts. They match the client's own tally of what it sent and saw, line for line.

## Found

- Fixed: [middleware-rate-limit#2](https://github.com/egao1980/middleware-rate-limit/issues/2) (a burst admitted N-1 when SECONDS/N was not a whole number of µs; fixed in 0.1.1, section 7) and [middleware-metrics#2](https://github.com/egao1980/middleware-metrics/issues/2) (the README example counted health probes; fixed in 0.1.1, section 3).
- Documented, not filed: a request refused by a later bucket or by a `forbid` still took tokens from the buckets before it (section 5: carol's refused `/login` took a `3;w=2` token; mallory's refusal shows `Remaining 2`). The spec says buckets are taken in order up to the first empty one, then step 2 decides.
