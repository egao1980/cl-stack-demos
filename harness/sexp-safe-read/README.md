# sexp-safe-read demo: untrusted S-expression text

`harness-demos-sexp-safe-read` shows **sexp-protocol 0.5.0** from GHCR ([serdes-protocol#10](https://github.com/egao1980/serdes-protocol/issues/10), [#20](https://github.com/egao1980/serdes-protocol/issues/20)) and **policy-protocol 0.6.0** reading policies through it ([policy-protocol#15](https://github.com/egao1980/policy-protocol/issues/15)). Plain `:sexp` decode is `read` with `*read-eval*` nil: `pkg::x` interns, `#S(...)` runs a constructor, `#+`/`#-` look at `*features*`. `safe-read-sexp` reads the same text with Eclector and never interns or evaluates. Everything is in [`src/demo.lisp`](src/demo.lisp); [`demo-output.txt`](demo-output.txt) is the last run.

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
