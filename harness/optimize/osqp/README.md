# Optimisation on OSQP: convex quadratic problems in doubles, with a stated accuracy

`harness-demos-optimize-osqp` runs **optimize-backend-osqp 0.1.0**, the backend of optimize-protocol on the [OSQP](https://github.com/osqp/osqp) solver, through the CFFI binding **cl-stack-osqp 1.0.0.0** (slice OP5b, [cl-stack#1069](https://github.com/egao1980/cl-stack/issues/1069)). It runs on optimize-protocol 0.4.0, next to the exact backends optimize-backend-qp 0.1.0 and optimize-backend-simplex 0.1.1 and to optimize-backend-highs 0.1.0, all from GHCR. The contract is in [cl-stack/docs/capabilities/optimize.md](https://github.com/egao1980/cl-stack/blob/main/docs/capabilities/optimize.md), sections "OP5b contract" and "Acceptance contract".

OSQP computes in doubles and iterates to a tolerance. The backend returns each number as the double OSQP gave, marks no answer exact, and states an accuracy with every answer. It claims no proof: whether an answer will do for a purpose is judged by `optimize-protocol/acceptance`, and the exact backends are there when it will not.

It is its own system in its own directory, like [`../highs/`](../highs/), so the optimize tour still runs without a native library. Every number comes from the run. The code is in [`src/demo.lisp`](src/demo.lisp), and [`demo-output.txt`](demo-output.txt) is the output of the last run, on the published packages.

## Run

```bash
cd harness/optimize/osqp
cl-repo run -- ros +Q run -- --non-interactive --eval '(require :asdf)' \
  --eval '(asdf:load-system :harness-demos-optimize-osqp)' \
  --eval '(uiop:quit (if (harness-demos-optimize-osqp:run-demos) 0 1))' > demo-output.txt 2>&1
```

It needs Roswell with SBCL and `cl-repo`. On Windows the launcher is `cl-repo.cmd`: put the three forms in a file and pass it with `--load` in place of the `--eval` options. A run takes about 20 seconds, nearly all of it the exact QP backend on the layout of 200 panels; `cl-repo` resolving the dependencies comes on top of that.

The `harness-demos` workflow does not run this project, for the reason given in [`../highs/README.md`](../highs/README.md): its matrix takes `harness/<name>`, and the parent `optimize` project is not in it.

## What each section shows

1. **A convex quadratic problem.** The point of a region nearest to (3, 3, 0), with a cross term: two rows and four bounds. OSQP answers (2.5, 0.75, 0.25) for 6, with the duals -3.75 and 3, in 50 iterations. `solution-exact-p` is NIL and `solution-accuracy` is the rational of `1d-6`, the accuracy the backend was made with. `osqp-backend-statistics` gives OSQP's status (`:solved`), the polish status (`:success`), the iterations, the residuals and the duality gap. The exact QP backend gives 5/2, 3/4, 1/4, 6, -15/4 and 3; the values agree to better than 1e-9.
2. **Good enough.** `judge` with the default criteria accepts the answer, and `explain-judgement` prints which criteria held. A purpose stated as two facts, `(:at-most :objective 0 601/100)` and `(:accuracy-limit 1/1000)`, is met. Two stricter purposes are refused, each with its reason: `(:accuracy-limit 1/1000000000)` (the answer states 1e-6) and `(:strict :row)` (the row `edge` is tight, so its limit lies inside the interval of the row). `accept` under the accuracy limit signals `optimize-not-accepted`; the handler prints its report and the restarts `continue`, `use-value` and `use-backend`, calls `(use-backend qp-backend)`, and gets the exact answer, accepted with accuracy 0.
3. **Least-squares layouts.** N panels share a width: a least width each, one required row for the total, and a weighted weak wish each, the weak level squared. It is the layout case of the backend's own tests, built with the protocol's public API. Neither backend has `:strengths`, so the protocol solves it by stages; a staged answer states no accuracy and has no duals. One `solve` on OSQP and on the exact QP backend at 25, 50, 100 and 200 panels, and on OSQP alone at 1000. The table has the times, the largest difference between the two answers, the largest difference from the optimum worked out without a solver, and how far OSQP's widths are from adding up to the total. A handler answers `osqp-not-converged` with `accept-answer` and counts the signals: none in these five solves. The exact backend is skipped at 200 panels when 16 times its time at 100 would be more than 30 s.
4. **Linear problems.** Three generated problems of the optimize tour on the exact simplex, on HiGHS and on OSQP: times, the difference of each float objective from the exact optimum, OSQP's iterations and statuses, and `judge` with the facts of the accepted conformance suite (no coarser than 1/1000, the objective's interval holds the exact optimum).
5. **Failure paths.** An infeasible problem: status `:infeasible`, OSQP's status `:primal-infeasible`, and its certificate as multipliers 1, -1, -1/2, which read `0 <= -1/2`. An unbounded one: status `:unbounded`, a feasible point and the ray, in two OSQP runs. Then the problem of section 1 with `:settings '(:max-iter 5)`, which signals `osqp-not-converged` (status `:max-iter-reached`) inside the restarts `continue` and `accept-answer`. With `accept-answer` the answer is `:optimal` with a stated accuracy of 1.1e+5 and two values below their lower bound; the default criteria still accept it, and `(:accuracy-limit 1/1000)` refuses it. With `continue` the condition is signalled 9 times and the solve ends on the answer of section 1, in the same 50 iterations.

## Measured

SBCL 2.6.11, Windows, x86-64, other work running beside it, from the committed output. One run each.

Section 3, N panels share a width with squared wishes:

```
  panels  rows  exact qp      OSQP        times faster  difference    to optimum    row         not conv.
      25    26  3.1 ms        0.4 ms      7             8.9e-16       8.9e-16       2.2e-16     0
      50    51  32.2 ms       0.9 ms      37            2.2e-15       2.2e-15       6.4e-16     0
     100   101  741.3 ms      1.9 ms      399           1.2e-11       1.2e-11       8.2e-16     0
     200   201  14397.4 ms    4.5 ms      3197          1.1e-11       1.1e-11       1.8e-16     0
    1000  1001  not run       133.4 ms                                2.0e-11       3.9e-15     0
```

The exact backend takes 14 s at 200 panels where OSQP takes 4.5 ms, and OSQP's widths are within 2e-11 of the exact optimum at every size: the answers were polished. The time is that of `solve`, the protocol's stages included.

Section 4, generated linear problems:

```
                          | time                                | objective              | OSQP
  variables  constraints  | simplex      HiGHS       OSQP        | HiGHS       OSQP       | iterations  status   polish          accepted
         10           10  | 5.2 ms       7.3 ms      3.7 ms      | 0           1.1e-17    |       5475  :SOLVED  :SUCCESS        yes
         20           20  | 12.1 ms      0.9 ms      4.7 ms      | 9.0e-11     3.3e-17    |       2775  :SOLVED  :SUCCESS        yes
         40           60  | 1280.4 ms    3.3 ms      70.4 ms     | 3.4e-12     1.6e-16    |      13625  :SOLVED  :SUCCESS        yes
```

OSQP takes thousands of ADMM iterations on a linear problem and is about twenty times slower than HiGHS at 40 x 60; its polished objective is the exact optimum to the last digits of a double. The first row's times include each backend's first call.

## What the demo found

- **The default criteria accept an unconverged answer.** The answer taken with `accept-answer` after 5 iterations states an accuracy of about 110000 and has `y = -0.29` and `z = -3.15` against lower bounds of 0. `(judge solution)` accepts it: at that accuracy every interval is wide enough to hold its limit, so nothing is "outside". This is what the acceptance contract says (crossing is good enough unless `(:strict KIND)` or `(:accuracy-limit L)` is stated), and it means a caller of `accept-answer` has to state an accuracy limit. Section 5 shows both judgements.
- **OSQP writes to the process's standard output.** The last line of `demo-output.txt`, `Polishing not needed - no active set detected at optimal point`, is OSQP's own, written to the C stream whatever `:verbose` is and flushed when the process ends. The README of optimize-backend-osqp names it as a gap of cl-stack-osqp 1.0.0.0.
- **A staged answer states no accuracy and has no duals**, as the backend's README says: the layouts of section 3 are judged here against the exact answer, not by their own statement.

No step was worked around.
