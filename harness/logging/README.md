# Logger names and redaction

`log-protocol` 0.3.0 in a small library and the application that calls it.

- The library's lines carry the library's name while the application runs in `COMMON-LISP-USER`, and a filter can silence it by that name. `log-record` names the logger when the level is computed.
- `redact-secrets` masks an API key and a session token from `with-context`, in text and in structured output. An own redactor cleans the message.
- A redactor that fails: the error reaches the caller, nothing is written, and a restart puts a working redactor in its place and logs again.

Run from this directory with the cl-repo client.

```bash
cl-repo sync
cl-repo run -- sbcl --noinform --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-logging")' \
  --eval '(harness-demos-logging:run-demos)'
```

[Captured output](demo-output.txt). The demo checks that no secret is in any line.
