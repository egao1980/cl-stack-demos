# Publish a value with a ready flag

The writer stores a payload, calls `(stack-atomic:memory-barrier :write)`
and sets a flag. The reader checks the flag before calling
`(stack-atomic:memory-barrier :read)` and reading the payload.

The demo checks the empty state first and joins the writer before checking
the value. Joining makes the example repeatable. A barrier only orders
memory accesses on the calling thread. It cannot wait for another thread.

Run from this directory with the cl-repo client.

```bash
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-atomic")' \
  --eval '(harness-demos-atomic:run-demos)'
```

The [captured output](demo-output.txt) shows the published value.
