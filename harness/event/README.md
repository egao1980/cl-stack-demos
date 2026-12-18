# Running promises from synchronous code

Loading `event-backend-libuv` registers the default backend. The
[demo](src/demo.lisp) runs a deferred sum, awaits a starter and awaits an
already resolved promise. Each call creates its own loop and closes it
before returning. Work scheduled on a different loop still needs that
loop to run.

From this directory run

```sh
cl-repo run -- sbcl --non-interactive --no-userinit \
  --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-event")' \
  --eval '(harness-demos-event:run-demos)'
```

See the [captured output](demo-output.txt).
