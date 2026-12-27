# Secrets out of texts, URLs, spans and logs

[redaction-protocol](https://github.com/egao1980/redaction-protocol) 0.1.0, and two of its users:

- `redact-text`: JSON, headers, YAML, a command line, printed Lisp, XML, a password in a URL.
- `redact-url`: one URL, masked for an error report.
- `redact-known-secrets`: the program's own API key in an answer, whole, cut or escaped.
- `secret-key-p`: which names hold a secret.
- telemetry-protocol 0.9.0: a span's attributes and an exception's message. The program still sees the whole message.
- log-protocol 0.4.0: `redact-secrets` on a message, its fields and a list.

```sh
cl-repo run -- sbcl --non-interactive --no-userinit \
  --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-redaction")' \
  --eval '(harness-demos-redaction:run-demos)'
```

[Captured output](demo-output.txt). The secrets are made up; the demo fails if a part of one is left. It needs no server or credentials.
