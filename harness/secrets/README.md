# Generate tokens without logging them

Load only `secrets-protocol` 0.4.0 in a fresh image. The demo requests 32
random bytes and checks the lengths of hexadecimal and URL-safe tokens.
With `*secrets-backend*` bound to `nil`, it checks that the OS still supplies
random bytes, that `:backend nil` signals `secrets-error`, and that passing
the original backend explicitly works.

Run from this directory with the cl-repo client.

```bash
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-secrets")' \
  --eval '(harness-demos-secrets:run-demos)'
```

The [captured output](demo-output.txt) contains only counts and status messages.
