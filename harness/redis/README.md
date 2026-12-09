# Redis demo: redis-protocol and cache-backend-redis on a scratch server

`harness-demos-redis` is a tour of **redis-protocol 0.1.0** and **cache-backend-redis 0.4.0** from GHCR: the redis-py job behind the [Python to Common Lisp](https://egao1980.github.io/python-to-cl/) Redis page. It starts its own `valkey-server` (or `redis-server`) on a free port with a scratch dir and no persistence, and stops it at the end.

Every result with a known answer is checked (40 checks). Everything is in [`src/demo.lisp`](src/demo.lisp). [`demo-output.txt`](demo-output.txt) is the last run, on macOS arm64 with SBCL 2.6.11 and Valkey 9.2.1.

## Run

```bash
brew install valkey        # or redis; REDIS_SERVER=/path/to/server picks one
cd harness/redis
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-redis")' \
  --eval '(harness-demos-redis:run-demos)' > demo-output.txt 2>&1
```

With no server binary on `PATH` the demo prints `SKIPPED: ...` and returns `T`.

## What each section shows

1. **A hash and a sorted set.** `HSET` / `HINCRBY` / `HGETALL` as an alist; `ZADD` with integer and float scores, `ZINCRBY`, `ZRANGE :rev :withscores` (scores as doubles), `ZRANK`, `ZSCORE`, `ZRANGE :byscore`.
2. **A stream with a consumer group.** `XGROUP CREATE ... MKSTREAM` (a second create is a `redis-server-error` with code `BUSYGROUP`), three `XADD`s with fixed ids, `XREADGROUP` for consumers alice (2 entries) and bob (1), `XPENDING` per consumer, `XACK`, nothing pending at the end.
3. **`run-transaction`.** `WATCH stock`, read 10, and a second connection sets it to 7 before `EXEC`: the first attempt gets a `redis-watch-error`, the second reads 7 and writes 4. A key changed on every attempt runs out of `:attempts 3` and signals `redis-watch-error`.
4. **Pub/sub.** A `run-subscriber` loop in its own thread with a handler for `SUBSCRIBE news` and one for `PSUBSCRIBE log.*`. `PUBLISH` answers the receiver count (0 for a channel nobody listens on); the thread prints the `:message` and the two `:pmessage`s with their pattern.
5. **cache-backend-redis.** `with-redis-cache` on a `redis://` URL with db 1: `cache-put :ttl 60` (`TTL` answers 60), `cache-get`, `cache-incr`, `cache-cas`. The backend is a `redis-connection`, so the hash, sorted set, stream and `run-transaction` calls work on it too, with the same retry when another client writes the watched key.

Parity: redis-protocol's own tests replay replies recorded through redis-py's RESP3 parser; 123 of 123 agree.

## Issues found

None.
