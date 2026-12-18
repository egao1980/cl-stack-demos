# Generate tokens without logging them

Load only `secrets-protocol` 0.3.0. The demo requests 32 random bytes and
checks the lengths of hexadecimal and URL-safe tokens. It then disables the
backend for one dynamic scope, catches `secrets-error`, and supplies the
original backend explicitly for one call.

Run from this directory with the cl-repo client.

```bash
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-secrets")' \
  --eval '(harness-demos-secrets:run-demos)'
```

The [captured output](demo-output.txt) contains only counts and status messages.
