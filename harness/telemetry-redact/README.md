# Secrets inside strings

`redact-text` of telemetry-protocol 0.7.0: JSON in a string, JSON inside JSON, HTTP headers, a value on the next line, a PEM key in YAML, a password in a URL. Then an exception whose message holds a secret: the program sees all of it, the span stores it redacted.

```sh
cl-repo run -- sbcl --non-interactive --no-userinit \
  --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-telemetry-redact")' \
  --eval '(harness-demos-telemetry-redact:run-demos)'
```

[Captured output](demo-output.txt). The secrets are made up; the demo fails if a part of one is left. It needs no server or credentials.
