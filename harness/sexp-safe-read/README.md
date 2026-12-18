# sexp-safe-read demo: untrusted S-expression text

`harness-demos-sexp-safe-read` uses **sexp-protocol 0.9.0** from GHCR to read settings and messages without interning symbols or evaluating input. It also shows how policy-protocol reads policies with the same reader. See [the runnable examples](src/demo.lisp) and [captured output](demo-output.txt).

## Run

```bash
cd harness/sexp-safe-read
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-sexp-safe-read")' \
  --eval '(harness-demos-sexp-safe-read:run-demos)' > demo-output.txt 2>&1
```

## Sections

1. **A settings file with an allowlist.** `:symbols '(defpolicy permit forbid ask :combining ...)`: DSL words read as the demo's own symbols, other words as strings (`project` → `"PROJECT"`).
2. **Hostile text.** `#.`, `#S`, `#+`, `#:`, `#1=`, `#P`, backquote, `cl-user::x`, a missing package and 5000 open parens: each is a `sexp-unsafe-syntax` with its reason, before anything runs. No constructor ran, the probe name is in no package. `:unknown-symbol :error` refuses unknown words. Bad input such as `(1 2` is a `serdes-decode-error`.
3. **`use-value`.** A handler puts `:removed` in place of each refused datum and reading goes on. `:depth` has no `use-value`.
4. **Through `serdes:decode`.** `(make-sexp-backend :safe t :symbols '(:on))`: `:on` stays a keyword, `:admin` reads as `"ADMIN"`, `:null` is built in. A qualified symbol is refused through `decode` untranslated, and `use-value` works through `decode` too.
5. **`:unknown-symbol` as a function** (0.5.0). `(lambda (name keywordp) ...)` gets each word not in `:symbols`; its value is the datum. Downcasing gives `plan-mode` → `"plan-mode"` while the string `"MyPolicy"` keeps its case. An error in the function is a `serdes-decode-error`; refused syntax never reaches it.
6. **`load-policy` on sexp** (policy-protocol 0.6.0). A policy file read and decided on logic-backend-datalog (`git status` permitted, `git push` with the sandbox off forbidden). `pkg::x` is refused as `policy-syntax-error` and interned nowhere; `#+sbcl` answered with `use-value`; an unknown keyword is a name and is not interned.
7. **Live streams.** Read `(1) 42 #| done |#` with `:preserve-whitespace t`. The list returns at its closing parenthesis and the space stays available. A trailing comment gives the requested EOF value. An unfinished list signals `serdes-decode-error`.
