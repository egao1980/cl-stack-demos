# Round-trip CSV values

The writer preserves a mixed-case symbol, leaves a NIL field empty and
prints a double without a Lisp type marker. The last field contains a
comma and ends in the escape character. The demo checks all four decoded
values, then reads a blank line followed by a quoted empty field using
both `decode` and `stack-serdes:with-event-parser`.

Run from this directory with the cl-repo client.

```bash
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-csv")' \
  --eval '(harness-demos-csv:run-demos)'
```

See the [captured output](demo-output.txt).
