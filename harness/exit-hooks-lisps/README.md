# Exit hooks and Ctrl-C on four Lisps: process-protocol 0.8.0

`harness-demos-exit-hooks-lisps` runs one short tour of **process-protocol 0.8.0** exit hooks and the portable `user-interrupt` condition (from GHCR) on **SBCL, ECL, CCL and ABCL** on macOS ([process-protocol#23](https://github.com/egao1980/process-protocol/issues/23), PR [#25](https://github.com/egao1980/process-protocol/pull/25)). Before 0.8.0 each user pushed onto `sb-ext:*exit-hooks*` and caught `sb-sys:interactive-interrupt`, so on the other Lisps nothing happened.

Each run shows:

- `add-exit-hook` / `remove-exit-hook` / `exit-hooks`: newest first, a hook added twice keeps one place, removing returns `T` then `NIL`.
- A bad designator (`42`) signals `type-error`; the handler picks the `store-value` restart and registers a function instead.
- `raise-signal :int` caught by `handler-case` on `user-interrupt` (the native class per Lisp: `interactive-interrupt` on SBCL and ECL, `interrupt-signal-condition` on CCL, process-protocol's own on ABCL).
- `handler-bind` on `user-interrupt` with the `continue` restart: the interrupted code resumes.
- At `uiop:quit` the hooks run once, newest first. One hook fails: it prints one `;; exit hook … failed` line, the others still run, and the exit code stays 0.

[`demo-output.txt`](demo-output.txt) is the last run (compile output cut). Each `[ok]` line is a check; 7 per Lisp.

## Run

```bash
cd harness/exit-hooks-lisps
L='(asdf:load-system "harness-demos-exit-hooks-lisps")'
R='(uiop:quit (if (harness-demos-exit-hooks-lisps:run-demos) 0 1))'
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' --eval "$L" --eval "$R"
cl-repo run -- ros -L ecl/26.5.5 +Q run -- --eval "$L" --eval "$R" < /dev/null
cl-repo run -- ros -L ccl-bin/1.14 +Q run -- --eval "$L" --eval "$R" < /dev/null
cl-repo run -- ros -L abcl-bin/1.9.3 +Q run -- --eval "$L" --eval "$R" < /dev/null
```

Needs `ros` with `ecl/26.5.5`, `ccl-bin/1.14` and `abcl-bin/1.9.3`.
