# Agent guardrails demo: typed tools, permissions, content checks

`harness-demos-agent-guardrails` loads its packages from GHCR and runs the demos below. [`demo-output.txt`](demo-output.txt) is the output of the last run.

## Run

```bash
cd harness/agent-guardrails
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-agent-guardrails")' \
  --eval '(harness-demos-agent-guardrails:run-demos)' > demo-output.txt 2>&1
```

## What it shows

A scripted model and ai-agent-protocol 0.28.0. The key in the texts is made up.

- **A typed tool:** `define-tool` makes the JSON Schema and the checks from one parameter list. The model forgets an argument, reads what is missing and calls again.
- **Permission rules:** `policy-explain` on the decision says which rule refused which command.
- **Guardrails:** a key in the prompt and in a tool's output is redacted before the model reads it. A key in the reply fails the run, or is redacted when the host picks the restart `redact`.
- **A host's own policy:** e-mail addresses may not go to tools, everything else is redacted.
