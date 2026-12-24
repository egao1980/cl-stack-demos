# Optimisation: an exact linear programme, strengths, and a layout session

`harness-demos-optimize` is a tour of **optimize-protocol 0.2.0** on **optimize-backend-simplex 0.1.1** and **optimize-backend-cassowary 0.1.0**, from GHCR. Sections 1 to 6 are slice OP0 ([cl-stack#1065](https://github.com/egao1980/cl-stack/issues/1065)): one-shot solves, certificates and cores. Sections 7 to 10 are slice OP1 ([cl-stack#1081](https://github.com/egao1980/cl-stack/issues/1081)): strengths, `:lex` objectives and sessions. The brief is [cl-stack/docs/capabilities/optimize.md](https://github.com/egao1980/cl-stack/blob/main/docs/capabilities/optimize.md).

A problem is plain data: variables, linear constraints and an objective. `solve` returns a solution whose status is a value (`:optimal`, `:infeasible`, `:unbounded`, `:budget`). Arithmetic is exact: rationals in, rationals out. A constraint may have a strength (`:strong`, `:medium`, `:weak`, with a weight): it gives way when the required ones leave no room, and a level is never traded for a weaker one. A session is a problem that changes: constraints and variables come and go, values are suggested for edit variables, and each `update` returns what moved.

Every number comes from the run. Each simplex answer of sections 1 to 6 is checked by `check-certificate`, and the small problems against the reference backend of `optimize-protocol/conformance`. In sections 7 to 10 the two backends are checked against each other: status, violation totals and objectives. The summary line reports the mismatches. The code is in [`src/demo.lisp`](src/demo.lisp) (sections 1 to 6) and [`src/layout.lisp`](src/layout.lisp) (7 to 10), and [`demo-output.txt`](demo-output.txt) is the output of the last run.

## Run

```bash
cd harness/optimize
cl-repo run -- ros +Q run -- --non-interactive --eval '(require :asdf)' \
  --eval '(asdf:load-system :harness-demos-optimize)' \
  --eval '(uiop:quit (if (harness-demos-optimize:run-demos) 0 1))' > demo-output.txt 2>&1
```

It needs Roswell with SBCL and `cl-repo`. A run takes about twenty seconds: half is the largest generated problem of section 6, the rest the rows of 100 panels in section 10.

## What each section shows

1. **A production plan.** A workshop makes chairs, tables and shelves under limits on carpentry hours, finishing hours and wood, with one contract for shelves. `problem-form` prints the problem as the data it was made from, and `read-problem` reads it back equal. `problem-rows` is the normal form: one row per constraint, then one per bound. The optimum is 21 tables and 12 shelves for a profit of 2010, in 5 iterations. The duals say what one more unit of a row is worth: 13 per carpentry hour, 3 per unit of wood, and -5 for each chair forced into the plan. The reference backend finds the same optimum. A second problem has the optimum `x = y = 1/4`, returned as rationals, and a float in a problem is read as its exact value.
2. **The certificate.** The optimal certificate is the values and a dual solution. `check-certificate` accepts it. Six damaged copies are refused, each with its reason: `:infeasible-point`, `:duality-gap`, `:dual-sign`, `:stationarity` and `:malformed` twice.
3. **Infeasible.** The same plan with an order for 35 tables. The answer is `:infeasible` with Farkas multipliers: the rows times the multipliers add up to `0 <= -70/3`. `infeasible-core` returns an irreducible core: the wood limit, the shelf contract, the order and the lower bound of chairs. Bounds are rows too. Without any one of the four, the rest can hold. The feasible plan has no core.
4. **Unbounded.** The plan without its capacity rows. The certificate is a feasible point and a ray (make more chairs for ever). The same certificate is refused against the plan with capacity rows (`:not-a-ray`).
5. **Conditions and restarts.** A product of two variables is an `optimize-syntax-error` with the offending form and a reason. With no backend, `solve` signals `optimize-no-backend`, and a handler that calls `use-backend` gets the answer. An integer variable is accepted as data, but `solve` signals `optimize-unsupported` (missing `:integer`). `:budget 1` returns a `:budget` solution; a handler for `optimize-budget-exceeded` (not an error) that calls `(store-value 100)` lets the solve go on to the optimum.
6. **Solve times.** Generated problems, feasible and bounded by construction, from 5 variables by 5 constraints to 60 by 80 (200 rows with the bounds): status, iterations, solve time and the time `check-certificate` takes.
7. **Strengths and `:lex`.** Twelve hours of one machine for three people: the length of the day is required, Ana needs 6 hours (`:strong`), Ben needs 5 (`:medium`), Cy wants 8 with the weight 1000000 and Ana wants 9 (both `:weak`). The answer is 6, 5 and 1: Cy's heavy wish gets the hour that is left before Ana's light one, and none of Ben's. `solution-violations` is `((cy-wants-8 . 7) (ana-wants-9 . 3))`, `problem-violation-totals` is `(0 0 7000003)`. With the stronger wishes taken out (`restrict-problem`) the heavy weak wish wins inside its level. Required rows that cannot hold are still `:infeasible`. A `:lex` objective answers with one number per objective, `(10 10)`, and a weak wish comes before both objectives: `(10 6)`. Each problem is solved twice: by the simplex backend, which has neither `:strengths` nor `:lex` and is run by the protocol's stages, and by the Cassowary backend natively. Status, values, totals and objectives are the same.
8. **A layout session** (ui-protocol's case). A window with a row of three panels, nav, main and side, each a `left` and a `width` variable. Required: the edges are chained with a gap of 8, the row fills the window, minimum widths. `:medium`: nav and side are equally wide. `:weak`: nav and side would like to be 240 wide. The session runs on the Cassowary backend. `session-problem` is printed once as data. After each `update` the demo prints the delta `((name old new) …)`, which lists only what moved, and draws the row as a line of text.
   - **Window sizes** 1200, 1000, 800, 700, 1000. The window's width is the required constraint `window`, replaced at each size (`remove-constraint`, `add-constraint` with the same id). It is not an edit variable: a suggested value is soft, and a window that is too narrow has to be `:infeasible`, not a wish that lost.
   - **A dragged divider.** `main.left` is an edit variable, `:strong`; each pointer move is one `suggest-value` and one `update`. Side follows nav while there is room, then the equal widths give way to the pointer, then the required minimums stop the divider at 472 while the pointer is at 520. The five moves take 6 pivots.
   - **A window of 600**, too narrow for 120 + 8 + 400 + 8 + 120: status `:infeasible`, an empty delta, the values of the last layout that worked still there. `session-infeasible-core` names seven of the eight required constraints by id, printed with what each means. At 700 the session answers again.
   - **A fourth panel** is added to the running session (two variables, three constraints, the window constraint moved to it) and removed again.
9. **Session conditions and restarts.** `optimize-session-error` with its reason and datum, the session unchanged each time: `:variable-in-use`, `:not-an-edit-variable`, `:unknown-constraint`, `:already-an-edit-variable`. `add-constraint` with an undeclared variable, a used id or an unknown level, and a required edit variable, are `optimize-syntax-error`s that leave the session as it was. `make-session` on a backend that declares `:sessions` and no `:strengths` signals `optimize-unsupported`; a handler that calls `use-backend` gets a session on the Cassowary backend. With no backend, `use-backend` with the simplex backend gives a re-solving session. `(update session :budget 1)` answers `:budget` and keeps the session usable; a handler that calls `(store-value 100)` lets it finish.
10. **Times of the layout case.** Rows of 3, 10, 30 and 100 panels built like the layout: time per pointer move on a Cassowary session and on a re-solving session of the simplex backend, both ending on the same `session-problem` with the same status and violation totals. Then the time of `session-infeasible-core` on each row in a window that is too narrow.

## Measured

SBCL 2.6.11, Windows, x86-64, from the committed output. Times in ms.

Sections 1 to 6: 0.2 ms at 10 x 10, 12 ms at 20 x 20, 0.09 s at 30 x 40, 1.2 s at 40 x 60 and 5.4 s at 60 x 80. Checking a certificate takes at most 12 ms.

Section 10, a pointer move (one `suggest-value` and one `update`), 4 a move around the divider's place:

```
                     constraints            | cassowary session (300 moves)   | simplex, re-solving
  panels  variables  req strong medium weak | first     ms/move  pivots/move | first     ms/move  moves  agree  times slower
       3          6    7      1      2    3 | 0.137     0.006           0.13 | 0.115     0.131       20  yes            22
      10         20   21      1      9   10 | 2.76      0.023           0.24 | 0.882     1.53        20  yes            68
      30         60   61      1     29   30 | 67.6      0.102           0.31 | 11.6      18.4        20  yes           181
     100        200  201      1     99  100 | 3091      1.24            1.01 | 549       357          7  yes           286
```

"first" is the first `update` of a fresh session, which solves the whole row. The simplex backend stayed under a second per move at every size, so no size was left out.

`session-infeasible-core` (irreducible) on the same rows in a window too narrow for the minimums:

```
  panels  required rows  update    core ids  core time
       3              7  0.060            7  0.196
      10             21  0.413           21  2.36
      30             61  3.71            61  45.8
     100            201  48.2           201  1418
```

A pointer move on a Cassowary session costs about 1.2 ms at 100 panels and one pivot, against about 0.4 s for a re-solve.

## Issues found

- **[egao1980/optimize-backend-simplex#3](https://github.com/egao1980/optimize-backend-simplex/issues/3).** Solve time grows steeply with size: 60 variables by 80 constraints takes 5.4 s for 808 iterations. The demo stops at 60 x 80.
- **[egao1980/optimize-backend-cassowary#1](https://github.com/egao1980/optimize-backend-cassowary/issues/1).** The first `update` of a Cassowary session is slower than a from-scratch solve by the simplex backend, and grows faster: 68 ms against 12 ms at 30 panels, 3.1 s against 0.5 s at 100 panels (776 pivots on a tableau of 400 rows by 1000 columns). Opening a window with a large layout pays this once.
- **[egao1980/optimize-backend-cassowary#2](https://github.com/egao1980/optimize-backend-cassowary/issues/2).** `session-infeasible-core` on the Cassowary backend takes 1.4 s at 100 panels in this run (2.3 s in an earlier one). The backend gives no Farkas certificate, so the protocol's default method starts from every row and drops them one by one.

No step was worked around.

## On HiGHS

[`highs/`](highs/) runs the same plan and the same generated problems on **optimize-backend-highs 0.1.0**, the native HiGHS solver (slice OP5a): answers in doubles turned into rationals and proved by `check-certificate`, solve times next to the exact simplex, a 15000-variable problem, an answer the checker refuses, and the missing native library with its restart. It is a separate system, so this tour needs no native library. See its [README](highs/README.md).
