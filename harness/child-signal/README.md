# Explicit child signalling

`harness-demos-child-signal` runs **process-protocol 0.13.0** and **process-backend-uiop 0.5.0** explicit signals on a child owned by the demo ([process-protocol#14](https://github.com/egao1980/process-protocol/issues/14)):

- `(kill h :signal :int :force t)` sends SIGINT, not SIGKILL: the child catches it and exits 40.
- `(kill h :signal (signal-number :int))` sends the numeric signal.
- `(kill h :signal :term :tree t)` on a child launched with `:process-group t` reaches the parent and its grandchild.
- `(kill h :signal :term :tree t)` on a handle without `:process-group` signals `process-group-error`; `continue` sends the signal to the direct child only.
- `(kill h :signal :sigbogus)` signals `process-signal-error`; `use-value :term` sends SIGTERM.

The child is [`child.sh`](child.sh). Every `[ok]` line is a check; the demo exits non-zero when one fails. Windows skips the Unix signal steps (targeted Ctrl+Break is follow-up process-backend-uiop#45).

[`demo-output.txt`](demo-output.txt) is the last run.

## Run

```bash
cd harness/child-signal
cl-repo run -- sbcl --non-interactive --no-userinit \
  --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-child-signal")' \
  --eval '(uiop:quit (if (harness-demos-child-signal:run-demos) 0 1))'
```
