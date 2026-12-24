# Optimisation on HiGHS: a native solver whose answers are checked in Lisp

`harness-demos-optimize-highs` runs the problems of the [optimize tour](../README.md) on **optimize-backend-highs 0.1.0**, the backend of optimize-protocol on the [HiGHS](https://github.com/ERGO-Code/HiGHS) solver, through the CFFI binding **cl-stack-highs 1.16.1.0** (slice OP5a, [cl-stack#1068](https://github.com/egao1980/cl-stack/issues/1068)). It runs on optimize-protocol 0.2.0, next to optimize-backend-simplex 0.1.1, all from GHCR. The contract is in [cl-stack/docs/capabilities/optimize.md](https://github.com/egao1980/cl-stack/blob/main/docs/capabilities/optimize.md), sections "OP5a contract".

HiGHS computes in doubles. The backend turns each double into the simplest fraction within its tolerance and returns the same kind of solution as the exact simplex backend, with a certificate. `solution-exact-p` is false on every answer. `check-certificate`, which is exact and uses no backend, says whether an answer is proved.

It is its own system in its own directory, so the optimize tour still runs without the native library. Every number comes from the run. The code is in [`src/demo.lisp`](src/demo.lisp), and [`demo-output.txt`](demo-output.txt) is the output of the last run, on the published packages.

## Run

```bash
cd harness/optimize/highs
cl-repo run -- ros +Q run -- --non-interactive --eval '(require :asdf)' \
  --eval '(asdf:load-system :harness-demos-optimize-highs)' \
  --eval '(uiop:quit (if (harness-demos-optimize-highs:run-demos) 0 1))' > demo-output.txt 2>&1
```

It needs Roswell with SBCL and `cl-repo`. A run takes one to two minutes; most of it is the exact simplex on the 15000-variable problem. Sections 4 and 7 start child Lisps with `ros` (through process-protocol). Section 4 gives two of them a heap of 8 GB (`ros dynamic-space-size=8192`).

The `harness-demos` workflow does not run this project: its matrix takes `harness/<name>` with the system `harness-demos-<name>`, starts `sbcl` directly, and the parent `optimize` project is not in it either. This one needs `ros` for its children and 8 GB for two of them.

## What each section shows

1. **The production plan on HiGHS.** The plan of the optimize tour with `(make-instance 'highs-backend)`: 21 tables and 12 shelves for 2010, the duals 13, 3 and -5, in 3 iterations. Values, objective and duals equal those of the exact simplex backend. `solution-exact-p` is NIL, and `check-certificate` accepts the certificate. `simplest-rational` is the rule that turns a double into a fraction.
2. **Infeasible on HiGHS.** The plan with an order for 35 tables. HiGHS's dual ray becomes a Farkas certificate in the protocol's form, and `check-certificate` accepts it. It is the exact simplex's certificate at half the scale. `infeasible-core` (the protocol's default method, re-solving on HiGHS) returns an irreducible core: wood, the order and the lower bounds of chairs and shelves. The exact simplex names another one, with the shelf contract in place of the bound of shelves. Both are irreducible.
3. **Solve times.** The six generated problems the optimize tour times, on both backends. On the machine of the committed output (SBCL 2.6.11, Windows, x86-64, other work running beside it) the exact simplex takes 12.5 ms at 20 x 20, 1.35 s at 40 x 60 and 5.8 s at 60 x 80; HiGHS takes 0.8 ms, 2.3 ms and 5.6 ms. Statuses agree on every row. The objectives are equal at 5 x 5 and 10 x 10 and agree to ten digits or more from 20 x 20 on, where `check-certificate` refuses HiGHS's answer (section 5).
4. **15000 variables.** A transportation problem of 100 sources and 150 sinks whose optimum, -4271, is known by construction. HiGHS solves it in 0.42 s (568 iterations), and `check-certificate` accepts the certificate in 0.20 s: a proved answer. The exact simplex backend runs on the same problem in child Lisps, each with a step budget and a time limit. On the default heap of a child (1 GB here) it dies with "Heap exhausted". With 8 GB and `:budget 2000` it returns a `:budget` answer after 3.1 s. With 8 GB and `:budget 30000` it reaches the same optimum in 37 s and 22254 iterations: 88 times as long as HiGHS.
5. **Not exact.** The 20 x 20 problem has an optimum with denominators in the millions (objective 1471068379/3060505). HiGHS's answer is within 9.0e-11 of it at the default tolerance, 12 of its 20 values are the exact ones, and `check-certificate` returns NIL with `:infeasible-point`: the point misses a row by 8.7e-8. The table shows the tolerances 1d-6, 1d-9, 1d-12 and 0; none gives a proved answer.
6. **The step budget.** A step is one HiGHS simplex iteration plus one closing step, so the plan takes 4. `:budget 0` and `:budget 3` return `:budget` solutions, `:budget 4` the optimum. A handler for `optimize-budget-exceeded` that calls `(store-value 100)` lets the solve go on. Allowed one step at a time, the condition is signalled exactly 4 times.
7. **The native library is missing.** In the parent image the library came from the installed overlay (`native/highs.dll`). A child Lisp loads a copy of the binding's sources with no library beside them. `asdf:load-system` signals `asdf-native:native-library-not-found`, an error whose report lists the eight paths tried. The handler prints it and the restarts `use-value` and `continue`, then calls `use-value` with the path of the real library; the load finishes and `(highs-version)` answers `"1.16.1"`.
8. **Costs of very different sizes.** Costs of 10^30 and 4 x 10^30: the backend scales costs and rows exactly, HiGHS solves the scaled problem, and the answer (x = 2, y = 1, objective 6 x 10^30, duals 2 x 10^30 and -10^30) has a certificate the exact checker accepts. An objective of 10^30 x + y is refused with an `optimize-error` that names the coefficient: HiGHS takes a cost below 10^-7 of the largest for zero. The exact simplex solves that one (objective 3).

## What the demo found

- **The exact simplex does finish the 15000-variable problem, given memory.** The contract calls this problem beyond the reach of optimize-backend-simplex ("not finished after 8 minutes"). On SBCL's default 1 GB heap under Roswell on Windows the solve exhausts the heap; with 8 GB it takes 37 s. Inside an image the exhausted heap shows as a solve that never returns and cannot be interrupted.
- **`ros run -- <argument>` doubles the backslashes of an argument on Windows.** `D:\a\b` reaches the Lisp as `D:\\a\\b`. The demo passes the script path with forward slashes.
