# Optimisation: an exact linear programme, its certificate, and why not

`harness-demos-optimize` is a tour of **optimize-protocol 0.1.0** on **optimize-backend-simplex 0.1.0** (slice OP0, [cl-stack#1065](https://github.com/egao1980/cl-stack/issues/1065)), both from GHCR. The brief is [cl-stack/docs/capabilities/optimize.md](https://github.com/egao1980/cl-stack/blob/main/docs/capabilities/optimize.md).

A problem is plain data: variables, linear constraints and an objective. `solve` returns a solution whose status is a value (`:optimal`, `:infeasible`, `:unbounded`, `:budget`). Arithmetic is exact: rationals in, rationals out. Every answer carries a certificate, a plain list that `check-certificate` checks with a few sums, without the backend.

Every number comes from the run. Each simplex answer is checked by `check-certificate`, and the small problems against the reference backend of `optimize-protocol/conformance`, which enumerates vertices. The summary line reports the mismatches. The code is in [`src/demo.lisp`](src/demo.lisp), and [`demo-output.txt`](demo-output.txt) is the output of the last run.

## Run

```bash
cd harness/optimize
cl-repo run -- ros +Q run -- --non-interactive --eval '(require :asdf)' \
  --eval '(asdf:load-system :harness-demos-optimize)' \
  --eval '(uiop:quit (if (harness-demos-optimize:run-demos) 0 1))' > demo-output.txt 2>&1
```

It needs Roswell with SBCL and `cl-repo`. A run takes about ten seconds; most of it is the largest generated problem.

## What each section shows

1. **A production plan.** A workshop makes chairs, tables and shelves under limits on carpentry hours, finishing hours and wood, with one contract for shelves. `problem-form` prints the problem as the data it was made from, and `read-problem` reads it back equal. `problem-rows` is the normal form: one row per constraint, then one per bound. The optimum is 21 tables and 12 shelves for a profit of 2010, in 5 iterations. The duals say what one more unit of a row is worth: 13 per carpentry hour, 3 per unit of wood, and -5 for each chair forced into the plan. The reference backend finds the same optimum. A second problem has the optimum `x = y = 1/4`, returned as rationals, and a float in a problem is read as its exact value.
2. **The certificate.** The optimal certificate is the values and a dual solution. `check-certificate` accepts it. Six damaged copies are refused, each with its reason: `:infeasible-point`, `:duality-gap`, `:dual-sign`, `:stationarity` and `:malformed` twice.
3. **Infeasible.** The same plan with an order for 35 tables. The answer is `:infeasible` with Farkas multipliers: the rows times the multipliers add up to `0 <= -70/3`. `infeasible-core` returns an irreducible core: the wood limit, the shelf contract, the order and the lower bound of chairs. Bounds are rows too. Without any one of the four, the rest can hold. The feasible plan has no core.
4. **Unbounded.** The plan without its capacity rows. The certificate is a feasible point and a ray (make more chairs for ever). The same certificate is refused against the plan with capacity rows (`:not-a-ray`).
5. **Conditions and restarts.** A product of two variables is an `optimize-syntax-error` with the offending form and a reason. With no backend, `solve` signals `optimize-no-backend`, and a handler that calls `use-backend` gets the answer. An integer variable is accepted as data, but `solve` signals `optimize-unsupported` (missing `:integer`). `:budget 1` returns a `:budget` solution; a handler for `optimize-budget-exceeded` (not an error) that calls `(store-value 100)` lets the solve go on to the optimum.
6. **Solve times.** Generated problems, feasible and bounded by construction, from 5 variables by 5 constraints to 60 by 80 (200 rows with the bounds): status, iterations, solve time and the time `check-certificate` takes. On the machine of the committed output (SBCL 2.6.11, Windows, x86-64): 0.2 ms at 10 x 10, 12 ms at 20 x 20, 0.09 s at 30 x 40, 1.2 s at 40 x 60 and 5.4 s at 60 x 80. Checking a certificate takes at most 12 ms. The reference backend takes 5 ms on a 3 x 3 problem, and agrees.

## Issues found

- **[egao1980/optimize-backend-simplex#3](https://github.com/egao1980/optimize-backend-simplex/issues/3).** Solve time grows steeply with size: 60 variables by 80 constraints takes 5.4 s for 808 iterations. The brief's "some thousands of constraints" is out of reach of 0.1.0. The demo stops at 60 x 80.

No step was worked around.
