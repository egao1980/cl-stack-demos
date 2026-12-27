# Tokens, one-time passwords and the OS secret store

Loads only `secrets-protocol` 0.6.0, with its `store`, `otp` and `os-store` systems, in
a fresh image. No crypto backend is needed.

**Tokens** (`run-demos`): 32 random bytes, a hexadecimal and a URL-safe token. With
`*secrets-backend*` bound to `nil` the OS still supplies random bytes, `:backend nil`
signals `secrets-error`, and passing the original backend works. The output has only
counts and status messages.

**Two-factor login** (`run-otp-demo`): a service and an authenticator app.

- The service makes the `otpauth://` URI for the QR code; the app reads it back and
  shows a code.
- `verify-totp` accepts the code once. The same code again, a wrong one, an old one
  and text that is no code are refused. A phone 30 seconds ahead still gets in.
- The secret is missing from the store: `secrets-error`, and the `use-value` restart
  supplies it.
- A mistyped secret is a `secrets-error`.

**A key in the OS secret store** (`run-os-store-demo`): Keychain, Credential Manager or
libsecret.

- First run: the key is not there, `secrets-error`. The `use-value` restart supplies what
  the user typed, and the handler stores it.
- Second run: the key comes from the store. `list-secrets` names the entries without
  reading them. They are removed at the end.
- Where no unlocked store exists, such as in a container, `secret-store-unavailable` says
  why. No dialog opens (`:prompt nil`).

The one-time password secret is the public one from the RFC 4226 test vectors, and the
time is fixed, so the output never changes. A real service must not print either URI or
secret.

Run from this directory with the cl-repo client.

```bash
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-secrets")' \
  --eval '(harness-demos-secrets:run-demos)' \
  --eval '(harness-demos-secrets:run-otp-demo)' \
  --eval '(harness-demos-secrets:run-os-store-demo)'
```

The [captured output](demo-output.txt), on macOS with the login keychain.
