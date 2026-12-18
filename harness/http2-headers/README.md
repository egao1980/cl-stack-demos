# Repeated request fields in HTTP/2

The demo feeds three decoded fields to a server stream in process. It uses
the public `http2/core:add-header` callback, so no socket or certificate is
needed. The first and third fields have the same name.

With `http-server-backend-http2` 0.8.0, `http2-stream-request-header-list`
returns both values in their original positions. The hash table returned
by `http2-stream-request-headers` still gives the last value.

Run from this directory and compare the [captured output](demo-output.txt).

```bash
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-http2-headers")' \
  --eval '(harness-demos-http2-headers:run-demos)'
```
