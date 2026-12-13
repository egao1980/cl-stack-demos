# REPL: calls from several threads on one connection

`harness-demos-repl-concurrency` uses **repl-protocol 0.11.1** ([egao1980/repl-protocol#60](https://github.com/egao1980/repl-protocol/issues/60)) with repl-backend-swank, **repl-backend-python 0.4.0** and **repl-backend-cdp 0.2.2** from GHCR. lisp-mcp 0.19.0 serves each MCP request on its own thread, so two `repl-eval`s, a `repl-describe` and a restart can hit one connection at once. Everything is in [`src/demo.lisp`](src/demo.lisp); [`demo-output.txt`](demo-output.txt) is the last run.

## Run

```bash
cd harness/repl-concurrency
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-repl-concurrency")' \
  --eval '(harness-demos-repl-concurrency:run-demos)' > demo-output.txt 2>&1
```

SBCL, `cl-repo`, `python3` and `node` on PATH. About 20 s. `run-demos` returns `T` when every check passes.

## What each section shows

1. **A Lisp image (Swank): side by side.** `repl-concurrent-p` is `T`. Eight callers evaluate at once, each 0.5 s: each gets its own value and its own output, in about 0.5 s total. While a 2 s evaluation runs, `repl-describe` answers at once.
2. **Four errors at once, then four ABORTs at once.** Four stops pending; four threads each invoke ABORT on the innermost one. Debugger calls take turns on every connection, so each ABORT leaves one stop and none gets another request's reply (0.10.5 failed here with `NIL fell through ECASE`).
3. **Node.js (CDP): calls take turns.** `repl-concurrent-p` is `NIL`: CDP console events and pauses carry no request id. Six callers each get their own `console.log` line (0.10.5 mixed them).
4. **Failure path.** Node is busy for 3 s. Another thread's `repl-describe` with `*repl-timeout*` 0.5 cannot get its turn: `repl-timeout` ("the connection's turn"), restarts `KEEP-WAITING` and `ABORT`. The handler picks `KEEP-WAITING`; the answer comes once the busy evaluation is done.
5. **Python: a stop beside other evaluations.** One caller divides by zero; three others get their values. The stop belongs to the first caller; its backtrace and ABORT.
