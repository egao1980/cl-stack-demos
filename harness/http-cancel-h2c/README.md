# Cancel tokens and cleartext HTTP/2

`harness-demos-http-cancel-h2c` shows what came with http-backend-async 0.9.0, against a loopback http-server-backend-http2 without TLS:

1. A request with an event-protocol cancel token: canceled from another thread, by a deadline, and before it starts. The caller gets the condition the token was canceled with, and the origin sees its connection close ([#191](https://github.com/egao1980/http-backend-async/issues/191)). A token with `:timeout` needs an event loop: the demo binds one.
2. `:http-version :http/2` on an `http://` URL: 8 threads share one connection. With `:auto` the same requests go over HTTP/1.1, on several ([#190](https://github.com/egao1980/http-backend-async/issues/190)).
3. The server restarts while its HTTP/2 connection is pooled; the next request is answered ([#201](https://github.com/egao1980/http-backend-async/issues/201)).
4. `drop-loop-connections`: closing a loop of your own without leaving its connections in the pool ([#196](https://github.com/egao1980/http-backend-async/issues/196)).

[`demo-output.txt`](demo-output.txt) is the last run, from the version lines on.

## Run

```bash
cd harness/http-cancel-h2c
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-http-cancel-h2c")' \
  --eval '(harness-demos-http-cancel-h2c:run-demos)'
```
