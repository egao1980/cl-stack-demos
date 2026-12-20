# Named test fixtures: rove-fixtures

`harness-demos-fixtures` is a tour of **rove-fixtures 0.1.1** ([egao1980/rove-fixtures](https://github.com/egao1980/rove-fixtures), [cl-stack#1000](https://github.com/egao1980/cl-stack/issues/1000)) on **rove 0.14.0**. It plays the pytest fixtures role: a fixture has a name, a value and a teardown, and Rove's around hooks give it a scope.

The fixtures ([`src/fixtures.lisp`](src/fixtures.lisp)):
- `tmp-dir`: a fresh scratch directory, deleted afterwards
- `store`: a small file-backed key/value store inside `tmp-dir` (a dependency)
- `counter`: a number, new for every instance
- `two-level`: teardown in two levels (a `yield` inside a `let`), the inner one fails

Each one prints a line when it sets up and when it tears down.

Files:
- [`src/suite.lisp`](src/suite.lisp): a plain Rove suite with `(use-fixtures :suite store)` and `(use-fixtures :each counter)`. One test fails on purpose.
- [`src/demo.lisp`](src/demo.lisp): sections 1 to 7 and `run-demos`.
- [`demo-output.txt`](demo-output.txt): the output of the last run.

Every result with a known answer is checked, and the summary counts the mismatches.

## Run

```bash
cd harness/fixtures
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-fixtures")' \
  --eval '(harness-demos-fixtures:run-demos)' > demo-output.txt 2>&1
```

You need SBCL and `cl-repo`. No network access beyond the first GHCR fetch. The committed file starts at the first demo line: the cl-repo sync and compile lines are cut.

## What each section shows

1. `deffixture` with `yield`, and `with-fixture`: the directory exists in the body and is gone afterwards.
2. Dependencies: `store` needs `tmp-dir`. Setup runs in dependency order and teardown in reverse. Inside an outer `with-fixture` of `tmp-dir`, `store` reuses that instance.
3. Teardown on every exit: an error in the body, and a `throw`. Both fixtures are torn down, newest first.
4. A Rove suite run with `rove:run-suite`. `use-fixtures :each counter` gives each test a fresh counter; `use-fixtures :suite store` shares one store. **Failure path:** `put-then-get-wrong` fails, and its counter is still torn down; the suite goes on, and the suite's `tmp-dir` is torn down last.
5. A hand-written hook combined with fixtures through `call-with-fixtures`.
6. Conditions and restarts: `fixture-not-active` (from `fixture-value` outside a scope) with `use-value`; `undefined-fixture` with `use-value` naming another fixture; `fixture-did-not-yield` at macroexpansion time, a `fixture-definition-error`.
7. Teardown levels (0.1.1, rove-fixtures#1): `two-level`'s inner teardown level signals an error; the outer level still runs, then the error reaches the caller.

## One hook per package

Rove keeps one `each-around` and one `suite-around` per package. `use-fixtures` defines that hook, so a later `use-fixtures` of the same scope, or a hand-written `rove:each-around`, replaces the earlier one. To keep your own hook, write it around `call-with-fixtures` (section 5).
