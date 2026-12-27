# Cache statistics on a metrics page

`harness-demos-cache-metrics` shows `cache-protocol/telemetry` of **cache-protocol 0.5.0** ([cache-protocol#6](https://github.com/egao1980/cache-protocol/issues/6)) with **telemetry-protocol 0.8.0**.

## Run

```bash
cd harness/cache-metrics
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-cache-metrics")' \
  --eval '(uiop:quit (if (harness-demos-cache-metrics:run-demos) 0 1))' > demo-output.txt 2>&1
```

No server is needed: the page is printed. [`demo-output.txt`](demo-output.txt) is from the published packages, macOS arm64, SBCL 2.6.11, without the compiler's lines.

## What each section shows

1. **A page of metrics for two caches.** Sessions (at most two) and thumbnails (at most 1000 octets): hits, misses, evictions, expirations, entries and weight, one sample per cache under the name the application gave.
2. **Nothing private on it.** The keys are e-mail addresses and paths, the values tokens. None of them is on the page.
3. **Read when the page is read.** Two minutes later the two sessions are over: two expirations and no entries, with no look-up in between.
4. **A cache that is not watched any more** is gone from the page.
5. **A Redis cache** ([cache-backend-redis#28](https://github.com/egao1980/cache-backend-redis/issues/28), **cache-backend-redis 0.6.0**) shows its hits and misses. They are counted in the client, so a page costs no request. Entries, weight and evictions are the server's and are not there. The server here is the library's fake one.

## Issues found

[cache-backend-redis#28](https://github.com/egao1980/cache-backend-redis/issues/28): a Redis cache kept no counters and was left out of the page. Fixed in 0.6.0, section 5.
