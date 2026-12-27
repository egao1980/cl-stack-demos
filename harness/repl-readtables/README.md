# REPL: compile a function in its file's own syntax

`harness-demos-repl-readtables` runs **repl-protocol 0.15.0** ([egao1980/repl-protocol#79](https://github.com/egao1980/repl-protocol/issues/79)) from GHCR against two live Lisp images, one through repl-backend-slynk and one through repl-backend-swank.

An editor sends one function of a file to a running image. The file is written in a syntax where `[a b]` makes a list. `repl-compile-string` now takes `:readtable`, the text of a form that gives the readtable. Code: [`src/demo.lisp`](src/demo.lisp). [`demo-output.txt`](demo-output.txt) is the last run.

## Run

```bash
cd harness/repl-readtables
cl-repo sync
cl-repo run -- sbcl --noinform --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-repl-readtables")' \
  --eval '(harness-demos-repl-readtables:run-demos)' > demo-output.txt 2>&1
```

SBCL and `cl-repo` on PATH. `run-demos` returns `T` when every check passes.

## What each session shows

1. **Without the option.** The function compiles with warnings, because `[*net*` and `]` are read as symbols. Calling it stops with an error.
2. **With `:readtable "(bracket-readtable)"`.** It returns `(100 200)`. The image reads as before afterwards.
3. **Failure path.** A form that gives a number is refused in the image: a `debugger-state` that names the value. After its ABORT restart the good definition is still there.
