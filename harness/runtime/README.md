# Start a clean SBCL child

This example uses `process-protocol:lisp-home` to find the current runtime's bundled systems. It passes `process-protocol:fresh-image-command` to `process-protocol:run` with two SBCL evaluation forms. The first checks that the demo package is absent from the child. The second prints its version for comparison with the parent. Then `process-protocol:environment` (0.15.0) lists this process's `NAME=VALUE` entries; a child started with that list plus `DEMO_TOKEN` and `:env-mode :replace` prints the token, and an entry without `=` is refused with `process-error` before any child starts (no restart is offered there yet: process-protocol#53).

Run from `harness/runtime/` with SBCL and cl-repo installed.

```sh
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' --eval '(asdf:load-system "harness-demos-runtime")' --eval '(harness-demos-runtime:run-demos)'
```

The demo signals an error if a check fails. See [captured output](demo-output.txt) and [process-protocol #44](https://github.com/egao1980/process-protocol/issues/44) and [#47](https://github.com/egao1980/process-protocol/issues/47).
