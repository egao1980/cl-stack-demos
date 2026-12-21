# Scoped telemetry attributes

Run this demo in this directory with telemetry-protocol 0.5.0 or later.

```sh
cl-repo run -- sbcl --non-interactive --no-userinit \
  --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-telemetry-context")' \
  --eval '(harness-demos-telemetry-context:run-demos)'
```

Compare the recorded span with the Prometheus counter in the
[captured output](demo-output.txt). Both include the tenant. The session ID
stays on the span by default, so each new session can reuse the same
counter. The tagged key `(:metrics "region")` adds a label only to the
counter. The default redaction policy removes the example API key from both.

The demo checks the results in memory and requires no server or credentials.
