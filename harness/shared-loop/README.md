# Shared I/O loop demo

`harness-demos-shared-loop` shows **http-backend-async 0.4.0** (pinned in the `.asd`):

- **#105 (0.3.0, PR #106):** a blocking `send` from any thread runs on a shared I/O group, per client (`:io-loop :own`) or per process (every other client, including the one `http:request` makes per call). Before, each calling thread made an event loop of its own.
- **#108 (0.4.0, PR #112):** the group runs several I/O threads, one loop each (`default-io-threads`: the processor count, at most 4; `:io-threads n` per client). 0.3.x had one, and 8 threads lost about a quarter of their req/s to it.
- **#104 (0.3.1, PR #110):** an IPv6 literal keeps its brackets in `Host`.
- **#107 (0.3.2, PR #111):** optional systems (http2, fast-websocket, codings) load under one lock, on the caller's thread.

Every request goes from real threads to a loopback Hunchentoot server run through http-server-protocol ([`src/origin.lisp`](src/origin.lisp)). The server counts requests, the requests in progress at once and the client connections (remote address and port) it saw. Sections 4 and 5c use a small TLS origin with the throwaway certificate in [`certs/`](certs/) (from harness/http-facade). [`demo-output.txt`](demo-output.txt) is the last run, from the version line on; the cl-repo sync and compile output before it is cut. The demo checks itself: 52 checks, 0 mismatches.

## Run

```bash
cd harness/shared-loop
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-shared-loop")' \
  --eval '(harness-demos-shared-loop:run-demos)' > demo-output.txt 2>&1
```

The httpx side ([`python/httpx_check.py`](python/httpx_check.py), output in [`python-output.txt`](python-output.txt)):

```bash
uv run --with httpx python python/httpx_check.py > python-output.txt 2>&1
```

## What each demo shows

1. **A group of loops for 8 threads.** 8 threads × 25 GETs, counted with a `:before` method on `make-event-loop`:
   - one `:io-loop :own` client (4 I/O threads here): 4 loops made, `io-group-loops-created` 4, 8 server connections for 200 requests;
   - the same with `:io-threads 1` (the 0.3 shape): 1 loop, 8 connections;
   - one caller thread on a group of 4: only the first I/O thread starts, 1 loop, 1 connection for 50 requests (a lone caller always gets worker 0, so keep-alive stays on one connection);
   - a fresh client per call (`http:request`, no `:client`): 4 loops (the process group), 8 connections;
   - the old shape for contrast, a libuv loop bound per thread: 8 loops.
   - A warm-up request runs first. The first request in the image takes about 0.2 s (later ones about 0.02 s); without the warm-up, row a paid that cost and showed ~800 req/s and 14 connections.
2. **A 60-thread burst.** One GET `/ok?ms=50` per thread, all at once:
   - `:max-in-flight-per-host 8`: `io-group-peak-in-flight` 8, server peak 8, 8 connections, 0 failures, 0.47 s (0.38 s is the floor);
   - the default client on the shared group (`*max-in-flight-per-host*` 16): peak 16, 0 failures.
3. **`:want-stream` from 4 threads.** `send` returns at the headers (0.02 s); each thread reads its 5 lines as they arrive (150 ms apart). At 0.4 s, 4 slots are held (a streamed body holds its slot) and there is no pump thread; afterwards in-flight is 0.
4. **First HTTPS requests from 8 threads (#107).** http2/client is installed but not loaded. 8 threads send their first HTTPS GET at once. `asdf:find-system`, `component-loaded-p` and `load-system` are wrapped with `sb-int:encapsulate`:
   - one caller thread did every `load-system` (http2/client once);
   - at most 1 thread was inside ASDF at a time;
   - 8 of 8 answered 200.
   - The `WARNING` / `STYLE-WARNING` lines in the output are http2's own load output.
5. **Errors on the caller's thread.**
   - a) `:timeout 1` on a slow path: `http-timeout-error` after 1.00 s, seen by a `handler-bind` on the calling thread. At the same time a caller interrupted with `throw` unwinds, and 20 other requests on the same client all succeed. Every slot comes back.
   - b) `close-async-client` with 3 requests in flight, one on each of 3 I/O threads: all three get `http-client-closed-error` at once (0.51 s), and so does a later send. All 3 I/O threads end.
   - c) A close-delimited HTTPS body ended by a TCP close with no close_notify. With `:strict-tls-eof t` and no handler, the caller gets `tls-ragged-eof-error` (87 octets read; the response in the condition has its 35-octet body). With a `handler-bind`, the handler runs on the calling thread, sees `CONTINUE` and `ABORT`, invokes `continue`, and gets the 200 with the whole body. The default client accepts the body, as Python's `suppress_ragged_eofs` does.
6. **Requests per second.** GET `/ok`, best of 3 runs; Hunchentoot answers on a thread per connection, so the server is part of every number:

   | | 1 thread | 8 threads |
   |---|---|---|
   | fresh client per call | 11113 | 32735 |
   | one client, shared group | 12730 | 33762 |
   | one client, `:io-threads 1` | 13253 | 25465 |
   | one client, `:io-threads 2` | 12310 | 30641 |
   | one client, `:io-threads 4` (default here) | 11022 | 35129 |
   | a bound loop per thread (old shape) | 13196 | 35941 |

   With 8 threads, 4 I/O threads run 1.38x the requests of one, and 0.98x the 8 bound loops. 0.3.2 (one I/O thread) was at 26767 against 34041 for bound loops. 1-thread numbers do not change: a lone caller stays on one I/O thread. Single runs swing by ±20% on this machine (other jobs share it), so compare rows of one run.
7. **IPv6 Host (#104).** Through a recording HTTP proxy on 127.0.0.1: `GET http://[::1]:8080/h` goes out with `Host: [::1]:8080`, and `http://[::1]/h` with `Host: [::1]`. A direct request to a listener on `::1` still fails on macOS with `EADDRNOTAVAIL` ([http-backend-async#109](https://github.com/egao1980/http-backend-async/issues/109), open).

## httpx cross-check

httpx 0.29.0 against an `http.server` keep-alive server, the same shapes:

- An `AsyncClient` with 8 tasks runs on 1 event loop over 8 connections. A sync `Client` shared by 8 threads also uses 8 connections.
- `httpx.Limits(max_connections=8)` with 60 threads or 60 tasks: server peak 8, 0 failures, about 0.5 s. That is the same bounded shape as `:max-in-flight-per-host 8`.
- 4 streams at once: the same line timings.
- `timeout=1`: `ReadTimeout` after 1.00 s. `AsyncClient.aclose()` with 3 in flight: `ReadError` at 0.50 s, then `RuntimeError` for a new request. That matches `http-client-closed-error`.
- A sync `Client.close()` from another thread does not end its requests in flight. They waited for their own 5 s `ReadTimeout`.
- The `Host` header for `[::1]` matches. httpx writes the absolute-form request line without brackets (`GET http://::1:8080/h`), which is not a valid URI. http-backend-async keeps the brackets there too.
- req/s are not comparable: the Python server is the limit (about 2–5k).

## Notes

- The first run on 0.4.0 lost 1 of 8 first HTTPS requests to `connect failed: errno 54` (ECONNRESET). The demo's TLS origin listened with usocket's default backlog of 5; with 4 I/O threads the 8 connects now really arrive at once. The origin uses `:backlog 64` now; the client was right to report it.
- #108 is closed by 0.4.0. #109 (IPv6 connect on macOS) is still open.
- On CCL, `default-io-threads` is 1: several libuv loops deadlock in CCL's callback lookup ([http-backend-async#113](https://github.com/egao1980/http-backend-async/issues/113)). This demo runs on SBCL.
