# HTTP body codecs

The [demo](src/demo.lisp) registers a UTF-8 note format under two media
types. HTTP sends the first name by default. The decoder also accepts the
second name with mixed case and a charset parameter.

Inside `http:with-data-codec`, the decoder counts bytes. Outside that scope
it reads the note again. An `unwind-protect` removes the registration even
if an assertion fails. All data stays in memory.

From this directory run

```sh
cl-repo run -- sbcl --non-interactive --no-userinit \
  --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-http-codecs")' \
  --eval '(harness-demos-http-codecs:run-demos)'
```

See the [captured output](demo-output.txt).
