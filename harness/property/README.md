# Property-based tests with shrinking: rove/property

`harness-demos-property` is a tour of **rove 0.12.1**'s opt-in system **`rove/property`** ([egao1980/rove#9](https://github.com/egao1980/rove/pull/9), tracking [cl-stack#589](https://github.com/egao1980/cl-stack/issues/589), brief: cl-stack `docs/capabilities/testing.md`). It is the Hypothesis role in the stack: generators, `for-all` / `defproperty`, integrated shrinking, seed replay. 0.12.1 ([egao1980/rove#10](https://github.com/egao1980/rove/pull/10)) adds a shrink pass that lowers equal choices together ([cl-stack#606](https://github.com/egao1980/cl-stack/issues/606)) and exports `property-unsatisfiable-skipped` ([cl-stack#607](https://github.com/egao1980/cl-stack/issues/607)).

Failing properties are the point, so the demo runs them through `check-property`, which returns a `property-result`, or through a Rove run whose report is captured and printed. The demo itself never crashes or exits nonzero on a failing property. Results with a known answer are checked; the summary reports the mismatches. Every minimal counterexample is compared with what Python Hypothesis finds for the same strategy and the same buggy code ([`python/xcheck.py`](python/xcheck.py)).

Code: [`src/code.lisp`](src/code.lisp) (the code under test: a run-length codec and a sorted merge, correct and buggy), [`src/suite.lisp`](src/suite.lisp) (a plain Rove suite), [`src/demo.lisp`](src/demo.lisp) (sections 1 to 9 and `run-demos`). [`demo-output.txt`](demo-output.txt) is the output of the last run.

## Run

```bash
cd harness/property
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-property")' \
  --eval '(harness-demos-property:run-demos)' > demo-output.txt 2>&1
```

It needs SBCL, `cl-repo` and `uv` (section 9 runs `uv run --no-project --with hypothesis python -I python/xcheck.py`; without `uv` that section is skipped). Network only for the first GHCR fetch and uv's first Hypothesis download. A run takes under 10 s on an M-series Mac once the packages are fetched, about 2 s of it the sleeping examples of the deadline demo. The committed file starts at the first demo line, with the cl-repo sync and compile lines cut.

## What each section shows

1. **Generators and combinators, sampled.** `sample` with `:seed 7` over every generator: `gen-integer` (unbounded, `:min -5 :max 5`, `:min 10`, `:max -100`), `gen-float`, `gen-boolean`, `gen-character`, `gen-string`, `gen-list`, `gen-alist`, `gen-instance`, `gen-element`, `gen-constant`, and every combinator: `gen-one-of`, `gen-tuple`, `gen-map` (product of two dice), `gen-such-that`, `gen-bind` (n, then a list of n copies of n). `gen-frequency` with weights 9 : 1 : 0 over 2000 draws (about 90 / 10 / 0 %). Bounds, alphabets, lengths, the filter and the bind are checked over 200 to 500 draws. Same seed, same sample; another seed, another sample.
2. **Properties that hold.** Reverse of reverse, sort idempotent, sort keeps the elements in order, float `+` commutes (`:examples 500`), the correct RLE codec round-trips, the correct merge equals sort of append, `assoc` on alists. Each prints its `#<PROPERTY-RESULT PASSED seed=... examples=...>`; the default is 100 examples.
3. **Real bugs, shrunk.** Seed 20261205, up to 1000 examples. Each row prints the first failing example and the shrunk one, with the shrink count:
   - `(< x 1000)`: 5255128610297 shrinks to 1000 in 58 steps.
   - sum of a list of naturals `< 1000`: a 162-character list shrinks to `(1000)`.
   - a string has no `#\a`: `"apCE"` to `"a"`.
   - `(< x 1.5d0)`: 1.918e18 to `2.0d0`, the simplest float that fails (Hypothesis agrees).
   - fewer than 3 elements: `(0 0 0)`; `(gen-tuple int int)` ordered: `(42 7)` to `(0 -1)`.
   - **a buggy run-length decoder** that reads one digit per count: the minimal failure is `"aaaaaaaaaa"` (encoded `"10a"`; the decoder then reads `#\a` as a count and signals `TYPE-ERROR`, which is a failing example too).
   - **a sorted merge that drops one copy on a tie**: two long random lists shrink to `((0) (0))`, merged to `(0)`.
4. **Seed replay.** A run with `*property-seed*` NIL picks a fresh seed and reports it. Rerunning with `:seed` or with `*property-seed*` bound gives the same first failure and the same shrunk counterexample (checked). The RLE property on seeds 1 to 6 finds different first failures; two seeds find no run of 10 in 1000 strings and pass; every failing seed reaches `"aaaaaaaaaa"`. Seed 5 starts from a run of b's; rove 0.12.0 stopped there at `"bbbbbbbbbb"`.
5. **Errors and Rove assertions are failures.** `(error "boom at ~d" x)` for `x > 10` shrinks to 11, and the result keeps the condition of the shrunk example (`boom at 11`). A failing `rove:ok` inside the body fails the example even though the body returns T. `(/ 10 v)` shrinks to 0 with `DIVISION-BY-ZERO`.
6. **`:examples`, `:deadline`, `:max-shrinks`.** `:examples 37` runs the body 37 times, `*property-examples*` 5 runs it 5 times. With `:deadline 0.225` and a body sleeping 0.05 s per unit of x, the slow example x = 9 shrinks to 5, the first that is too slow; the `deadline-exceeded` readers give elapsed and deadline. `*property-deadline*` does the same. `:max-shrinks` 0, 1, 3, 10, 1000 on the sum property: 0 keeps the first failure, 10 gets to `((847370401))`, the full run to `((1000))` in 33 steps. `*property-max-shrinks*` 2 likewise.
7. **Filters and their conditions.**
   - a. `gen-such-that` multiples of 50 with `:max-tries 3`: only 4 of 100 examples run, the rest are skipped, and the property still passes. A `handler-bind` around `check-property` never sees `generator-exhausted`: the runner's own handler is inner and invokes `skip-example` first.
   - b. Shrunk values keep the filter: even x, `(< x 100)` shrinks to 100.
   - c. Outside the runner, `sample` on a filter that never holds lets `generator-exhausted` reach the caller; the demo prints its report and readers (`generator-exhausted-generator`, `-tries`) and shows there is no `skip-example` restart there.
   - d. Every example skipped: `check-property` signals `property-unsatisfiable` (a `property-error`), handled with `handler-case`; the exported reader `property-unsatisfiable-skipped` gives 10.
   - e. The `skip-example` restart is live while generators draw, so a `gen-map` function can `invoke-restart` it to reject odd numbers: 49 of 100 examples run, no odd value reaches the body. Inside the property body the restart is not available (`assume` is out of scope for v1). A `gen-map` that always skips gives `property-unsatisfiable` with 25 skipped.
8. **`for-all` and `defproperty` in a Rove suite.** `src/suite.lisp` has four tests: `reverse-twice` (`defproperty`) and `sort-is-idempotent-and-ordered` (`deftest` + `for-all`) hold; `rle-round-trip` and `merge-keeps-every-element` (with a `rove:ok` inside the body) fail. `rove:run-suite :style :spec` output is printed unedited: the passing assertions say "Property holds for 200 examples (seed ...)"; the failing ones name the counterexample, the seed and the shrink count, and the merge test reruns the shrunk example with its `ok` shown, values and all. `run-suite` returns NIL.
9. **rove/property against Hypothesis.** `python/xcheck.py` (Hypothesis 6.170.29 via `uv run --with hypothesis`) runs `hypothesis.find` on the same strategies and the same buggy RLE decoder and merge. With seed 20261205 all 9 minima agree: 1000, `(1000)`, `"a"`, `2.0d0`, `(0 0 0)`, `(0 -1)`, `"aaaaaaaaaa"`, `((0) (0))`, 11.
   **9b. Values that must shrink together.** Two equal naturals ≥ 5, a run of 3 over `"ab"`, and the RLE bug, on seeds 1 to 20. Lowering one of two equal values alone makes the example pass, so these need the 0.12.1 pass. Every failing seed now reaches the Hypothesis minimum:

   | case | Hypothesis | rove 0.12.1, seeds 1-20 | rove 0.12.0 (last run) |
   |---|---|---|---|
   | equal pair ≥ 5 | `(5 5)` | `(5 5)` on 12 of 12 failing seeds, 8 pass | `(5 5)` x5; `(88 88)` x2, `(71 71)`, `(85 85)`, `(51 51)`, `(46 46)`, `(96 96)`; 8 pass |
   | run of 3 | `"aaa"` | `"aaa"` on 20 of 20 | `"aaa"` x12, `"bbb"` x8 |
   | RLE run of 10 | `"aaaaaaaaaa"` | `"aaaaaaaaaa"` on 13 of 13 failing seeds, 7 pass | seeds 1-6 only: `"aaaaaaaaaa"` x3, seed 5 `"bbbbbbbbbb"`, 2 pass |

   All minima together: 11 of 11 match Python Hypothesis. The 0.12.0 column comes from the previous `demo-output.txt` in git; that run printed counts, not seed by seed.

## Issues found

egao1980/rove has issues turned off, so these are on cl-stack. Both are fixed in rove 0.12.1, and this run shows it:

- **[egao1980/cl-stack#606](https://github.com/egao1980/cl-stack/issues/606).** Shrinking missed values that must change together: `(n n)` pairs stopped above `(5 5)`, `"bbb"` stayed `"bbb"`, the RLE bug stopped at `"bbbbbbbbbb"` on seed 5. Fixed by a pass that lowers equal choices together (sections 4 and 9b).
- **[egao1980/cl-stack#607](https://github.com/egao1980/cl-stack/issues/607).** `property-unsatisfiable-skipped` was not exported. Now it is; section 7d uses it.

Nothing new misbehaved in this run: 145 checks, 0 mismatched.
