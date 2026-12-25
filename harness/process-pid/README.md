# Stop a server by its pid file

`harness-demos-process-pid` runs **process-protocol 0.18.0** with **process-backend-uiop 0.8.0** from GHCR. The setting: a server started by someone else left a pid file, and we must stop it: TERM, wait, then KILL (the collab-mcp `stop` case, [process-protocol#62](https://github.com/egao1980/process-protocol/issues/62)). We hold no process handle, only the pid.

```lisp
(when (process-protocol:pid-alive-p pid)
  (process-protocol:signal-pid pid :term))   ; => T sent, NIL no such process
```

Every `ok` line is a check; the last line counts the mismatches. Code: [`src/demo.lisp`](src/demo.lisp). [`demo-output.txt`](demo-output.txt) is one run (macOS, SBCL).

## Run

```bash
cd harness/process-pid
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-process-pid")' \
  --eval '(uiop:quit (if (harness-demos-process-pid:run-demos) 0 1))' > demo-output.txt 2>&1
```

## What each section shows

1. **Stop by pid file.** `sh` starts `sleep 60` in the background, writes `$!` to `server.pid` and exits: the server is no child of ours. `pid-alive-p` sees it, `signal-pid :term` stops it, `pid-alive-p` then says gone, and a second `signal-pid` gives NIL, not an error. A server that traps TERM survives it and is stopped with `:kill`.
2. **Failures.** Pid 1 (another user's process) refuses the signal: `process-signal-error` with errno 1, while `pid-alive-p 1` stays T. Pid 0 is a `type-error`. An unknown signal name (`:terminate`) is a `process-signal-error` whose `use-value` restart takes `:term` and the signal goes out. `launch` with the misspelt `:stdin` is a `process-error` naming the keyword ([process-protocol#63](https://github.com/egao1980/process-protocol/issues/63)), where 0.17.0 ignored it.
