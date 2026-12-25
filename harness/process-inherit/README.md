# Inherited stdio: a terminal stays a terminal

`harness-demos-process-inherit` runs **process-protocol 0.17.0** with **process-backend-uiop 0.7.0** from GHCR ([process-backend-uiop#62](https://github.com/egao1980/process-backend-uiop/issues/62), the backend half of [process-protocol#15](https://github.com/egao1980/process-protocol/issues/15)). The setting: a tool starts `$EDITOR` or a pager, and the child must get this process's own terminal, not a pipe.

```lisp
(process-protocol:supports-p :inherit-stdio)                         ; => T
(process-protocol:run '("vi" "notes.txt")
                      :input :inherit :output :inherit :error-output :inherit)
;; => 0, NIL, NIL, NIL  (nothing captured)
```

The run goes under `script(1)`, so this process's stdin is a pty and the child's `[ -t 0 ]` shows whether it got it. Every `ok` line is a check; the last line counts the mismatches. Code: [`src/demo.lisp`](src/demo.lisp). [`demo-output.txt`](demo-output.txt) is one run.

## Run

```bash
cd harness/process-inherit
script -q /dev/null cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-process-inherit")' \
  --eval '(uiop:quit (if (harness-demos-process-inherit:run-demos) 0 1))' < /dev/null 2>&1 \
  | tr -d '\r' > demo-output.txt
```

On Linux: `script -qec "<command>" /dev/null`.

## What each section shows

1. **The capability.** `supports-p :inherit-stdio` is T.
2. **Output.** `run :output :inherit`: the child's line lands in this process's stdout (in `demo-output.txt` between the section lines), and `run` returns `NIL` for it. A `launch` handle has no streams for inherited stdio.
3. **A terminal stays a terminal.** With `:input :inherit` the child's `[ -t 0 ]` is true (`TTY`); the control run with `:input nil` gets `NOTTY`.
4. **Failures.** `:process-group t` with `:input :inherit` signals `process-group-error` (a child on our terminal stays in our group on Unix). A slow child on inherited stdout with `:timeout 1` signals `process-timeout-error`; `continue` waits again and the child finishes.

## Issues found

None.
