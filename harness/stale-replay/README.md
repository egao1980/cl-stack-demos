# Stale connection replay demo

`harness-demos-stale-replay` shows **http-backend-async 0.8.0**'s opt-in replay of a POST on a stale pooled connection (http-backend-async#77).

The origin ([`src/demo.lisp`](src/demo.lisp)) is a loopback listener. It answers the first request on each connection with a keep-alive response, then reads the next request and closes the connection without an answer. That is what a client sees when the server's idle timeout ends a pooled connection just as a request goes out. [`demo-output.txt`](demo-output.txt) is the last run.

## Run

```bash
cd harness/stale-replay
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-stale-replay")' \
  --eval '(harness-demos-stale-replay:run-demos)' > demo-output.txt 2>&1
```

## What it shows

Each section does a GET that puts the connection in the pool, then a second request on that pooled connection.

1. **GET (default).** The second GET reads EOF before any response octet and is sent again on a fresh connection: `200`.
2. **POST (default).** A POST is not idempotent, so it is not sent again: `http-incomplete-response`.
3. **`:retry-stale-non-idempotent t`** on `make-http-client`: the POST is sent again on a fresh connection: `200`.
4. **`http-backend-async:*retry-stale-non-idempotent*`** bound to T: the same for clients that do not set the key.

The "origin saw" line shows the cost: with the replay the origin received the POST twice. Opt in only where a repeated request is harmless.
