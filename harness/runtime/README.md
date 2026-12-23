# Start a clean SBCL child

This example uses `process-protocol:lisp-home` to find the current runtime's bundled systems. It passes `process-protocol:fresh-image-command` to `process-protocol:run` with two SBCL evaluation forms. The first checks that the demo package is absent from the child. The second prints its version for comparison with the parent.

Run from `harness/runtime/` with SBCL and cl-repo installed.

```sh
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' --eval '(asdf:load-system "harness-demos-runtime")' --eval '(harness-demos-runtime:run-demos)'
```

The demo signals an error if either check fails. See [captured output](demo-output.txt) and [process-protocol #44](https://github.com/egao1980/process-protocol/issues/44).
