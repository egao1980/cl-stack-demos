# Response size limits demo

`harness-demos-response-limits` shows **http-protocol 0.8.0**'s response size limits on both HTTP client backends: **http-backend-dexador 0.3.0** (on dexador 0.9.16.7, from the egao1980/dexador fork) and **http-backend-async 0.7.0**. The limits came from http-protocol#96 and http-backend-dexador#59: before 0.3.0 a dexador client made an array as long as the Content-Length the server announced, before the first body octet arrived, and inflated a gzip body without bound.

Every origin is a loopback listener that answers with canned octets and hangs up ([`src/demo.lisp`](src/demo.lisp)). The largest allocation is the 20 MB a lying Content-Length costs when no limit is in the way. [`demo-output.txt`](demo-output.txt) is the last run, from the version line on.

## Run

```bash
cd harness/response-limits
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-response-limits")' \
  --eval '(harness-demos-response-limits:run-demos)' > demo-output.txt 2>&1
```

## What it shows

Each row runs on both backends. The Content-Length rows also show the octets consed during the call (SBCL).

1. **The four limits.** Client `:defaults` keys, else the specials of the same name; NIL means no limit. `client-response-limit` is what a backend reads.
2. **An endless head.** A header line that never ends stops at `:max-response-header-octets` 8192. With the default (1 MiB) the origin hangs up first: `http-incomplete-response`.
3. **A lying Content-Length.** `Content-Length: 20000000` and no body is refused on dexador under a 1000-octet limit before anything is allocated (624 octets consed in the last run). Under the default limit (1 GiB) dexador makes the 20 MB array first, then reports the short body. async counts the body as it comes, so it never allocates the 20 MB, but it waits for the body and reports `http-incomplete-response` instead of refusing the length (filed as http-backend-async#161).
4. **A gzip bomb.** 1,687 octets that inflate to 256 KiB stop at a 10,000-octet limit (under it on the wire, over it decoded). NIL reads it all. A `let` of `http-protocol:*max-response-body-octets*` is the default for a client that does not set the key; async reads the specials on its I/O thread, so a caller's `let` does not reach a blocking `send` (filed as http-backend-async#160).
5. **Stacked codings.** Six codings in Content-Encoding are over the default `:max-content-codings` (5).
6. **`:want-stream t`.** A streamed body has no body limit: the caller reads what it wants.
7. **Handling it.** The protocol has no restart for this: the caller catches `http-response-too-large`, raises the key named by `http-response-too-large-limit-name` and sends again.

`:max-interim-responses` has no row: dexador returns a 1xx as the response, so only async counts them (its own tests cover it).
