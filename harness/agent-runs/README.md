# Agent runs demo: what a run reports

`harness-demos-agent-runs` loads its packages from GHCR and runs the demos below. [`demo-output.txt`](demo-output.txt) is the output of the last run.

## Run

```bash
cd harness/agent-runs
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-agent-runs")' \
  --eval '(harness-demos-agent-runs:run-demos)' > demo-output.txt 2>&1
```

## What it shows

A scripted model drops the first request, calls a tool that fails, then answers (ai-agent-protocol 0.27.0).

- **Log lines:** the run writes one log-protocol line for its start, the retry, the failed tool and its end, each with the session and step. The tool's arguments and error text stay out. At level `:warn` only the two problems are left.
- **Event kinds:** `(agent-event-kinds)` with `agent-event-kind-documentation`, and how often this run reported each.
- **An observer for one kind:** an `observe-agent-run` method specialized on `(eql :retry)`.
