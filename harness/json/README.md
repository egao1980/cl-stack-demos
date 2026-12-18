# Duplicate JSON names

The input `{"color":"blue","color":"gold"}` has two values for one name.
The [demo](src/demo.lisp) binds `stack-json:*json-duplicate-keys*` to
`:error` and overrides it on individual calls. Both Jzon and Yason return
`"blue"` for `:first` and `"gold"` for `:last`. The call without an
override signals `json-parse-error` and identifies `color`.

From this directory run

```sh
cl-repo run -- sbcl --non-interactive --no-userinit \
  --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-json")' \
  --eval '(harness-demos-json:run-demos)'
```

See the [captured output](demo-output.txt).
