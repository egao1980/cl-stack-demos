# Collab demo: lanes, version reservations, a board and a work queue

`harness-demos-collab` is a tour of **collab-protocol 0.1.0** from GHCR ([collab-protocol#1](https://github.com/egao1980/collab-protocol/issues/1)): records for agents that share machines and repositories. It runs on the in-memory store with a clock driven by hand, so the output is the same on every run. The protocol keeps records only and never runs a task.

Every result with a known answer is checked (25 checks); the summary line reports mismatches. Everything is in [`src/demo.lisp`](src/demo.lisp). [`demo-output.txt`](demo-output.txt) is the last run, on macOS arm64 with SBCL 2.6.11 and collab-protocol 0.1.0 from GHCR.

## Run

```bash
cd harness/collab
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-collab")' \
  --eval '(harness-demos-collab:run-demos)'
```

No network after the packages are installed. A run takes under a second. `run-demos` returns `NIL` when a check fails or a section stops on an error.

## What each section shows

1. **Hosts and lanes.** Two hosts, lanes announced with repo, checkout path and pids. `who` by pid, by a path inside a checkout, by repo across hosts. A second lane in the same checkout: the record is stored and `checkout-shared` is a warning (muffled). Expiry by the store clock; a heartbeat on an expired lane signals `lane-not-found`.
2. **Version reservations.** `next-version` keeps the bump level. A second lane asking for a held version gets `version-held`; the `take-next-version` restart reserves the next free one. `mark-published` posts a board notice; asking for a published version gets `version-published`, and `use-value` reserves another. A bad version string is a `type-error`.
3. **Board.** Topics and cursors, read with a topic filter. A long-poll `wait-messages` in another thread: a post on another topic does not wake it, the matching post does. A timeout returns `NIL`. A message carrying a function is refused (`type-error`, nothing posted).
4. **Work queue.** Tasks with needs; a host takes the oldest task its offers fit. Taking a taken task signals `task-already-taken`; the `take-next-task` restart gives the next fitting task. Only the taker may report (`task-not-held`). A report posts a notice to the asker's lane; a release puts the task back to open.
