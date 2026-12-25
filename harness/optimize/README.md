# Optimisation: an exact linear programme, strengths, a layout session, quadratic objectives, integer variables, the region of a problem

`harness-demos-optimize` is a tour of **optimize-protocol 0.6.0** on **optimize-backend-simplex 0.3.0**, **optimize-backend-cassowary 0.1.0** and **optimize-backend-qp 0.1.0**, with **sat-protocol 0.7.1** on **sat-backend-cdcl 0.5.1** behind the bridge, from GHCR. Sections 1 to 6 are slice OP0 ([cl-stack#1065](https://github.com/egao1980/cl-stack/issues/1065)): one-shot solves, certificates and cores. Sections 7 to 10 are slice OP1 ([cl-stack#1081](https://github.com/egao1980/cl-stack/issues/1081)): strengths, `:lex` objectives and sessions. Sections 11 to 15 are slice OP2 ([cl-stack#1111](https://github.com/egao1980/cl-stack/issues/1111)): quadratic objectives, squared levels, the convexity check and KKT certificates, on the exact QP backend. Sections 16 to 21 are slice OP3 ([cl-stack#1133](https://github.com/egao1980/cl-stack/issues/1133)): integer and Boolean variables by branch and bound, the status `:feasible` with a bound and a gap, acceptance criteria that judge such an answer for its purpose, and the bridge to sat-protocol. Sections 22 to 27 are slice OP7 ([cl-stack#1143](https://github.com/egao1980/cl-stack/issues/1143)): the region of a problem, with `implied-bounds`, `entails-p` and its evidence, and `project`. The brief is [cl-stack/docs/capabilities/optimize.md](https://github.com/egao1980/cl-stack/blob/main/docs/capabilities/optimize.md).

A problem is plain data: variables, linear constraints and an objective. `solve` returns a solution whose status is a value (`:optimal`, `:infeasible`, `:unbounded`, `:budget`). Arithmetic is exact: rationals in, rationals out. A constraint may have a strength (`:strong`, `:medium`, `:weak`, with a weight): it gives way when the required ones leave no room, and a level is never traded for a weaker one. A session is a problem that changes: constraints and variables come and go, values are suggested for edit variables, and each `update` returns what moved. Since 0.3.0 an objective may be quadratic (`(square q)` and products up to degree 2), and a level may total its errors squared (`:violation`), which spreads them over its rows. Since 0.5.0 a variable may be `:integer` or `:boolean`, an answer that is not proven optimal has the status `:feasible` and a proven bound, and no option anywhere takes a gap tolerance: whether such an answer is good enough is for its purpose to say, as acceptance criteria. Since 0.6.0 a problem can be asked what its required constraints allow, apart from any objective or wish: the range of an expression, whether a constraint follows, and what is left when some variables are eliminated.

Every number comes from the run. Each simplex answer of sections 1 to 6 is checked by `check-certificate`, and the small problems against the reference backend of `optimize-protocol/conformance`. In sections 7 to 10 the two backends are checked against each other: status, violation totals and objectives. In sections 11 to 15 the small answers are compared with values worked out by hand and with the reference backend, and the larger ones are proved by `check-certificate`. In sections 16 to 21 the integer answers are compared with values worked out beforehand, with the reference backend where it is small enough, and branch and bound with the bridge. In sections 22 to 27 the bounds are compared with values worked out by hand and with the reference backend, the projections with hand-worked forms, and every piece of evidence is read by `check-entailment`. The summary line reports the mismatches. The code is in [`src/demo.lisp`](src/demo.lisp) (sections 1 to 6), [`src/layout.lisp`](src/layout.lisp) (7 to 10), [`src/quadratic.lisp`](src/quadratic.lisp) (11 to 15), [`src/integer.lisp`](src/integer.lisp) (16 to 21) and [`src/region.lisp`](src/region.lisp) (22 to 27), and [`demo-output.txt`](demo-output.txt) is the output of the last run.

## Run

```bash
cd harness/optimize
cl-repo run -- ros +Q run -- --non-interactive --eval '(require :asdf)' \
  --eval '(asdf:load-system :harness-demos-optimize)' \
  --eval '(uiop:quit (if (harness-demos-optimize:run-demos) 0 1))' > demo-output.txt 2>&1
```

It needs Roswell with SBCL and `cl-repo`. On Windows the launcher is `cl-repo.cmd`: put the three forms in a file and pass it with `--load` in place of the `--eval` options. The tour itself takes 30 to 45 seconds, depending on what else the machine runs. Most of it is the largest generated problem of section 6, the rows of 100 panels in section 10, the rows of 100 and 200 panels in section 15, and the bridge's two larger knapsacks in section 21 (5 seconds). `cl-repo` resolving the dependencies comes on top of that.

## What each section shows

1. **A production plan.** A workshop makes chairs, tables and shelves under limits on carpentry hours, finishing hours and wood, with one contract for shelves. `problem-form` prints the problem as the data it was made from, and `read-problem` reads it back equal. `problem-rows` is the normal form: one row per constraint, then one per bound. The optimum is 21 tables and 12 shelves for a profit of 2010, in 5 iterations. The duals say what one more unit of a row is worth: 13 per carpentry hour, 3 per unit of wood, and -5 for each chair forced into the plan. The reference backend finds the same optimum. A second problem has the optimum `x = y = 1/4`, returned as rationals, and a float in a problem is read as its exact value.
2. **The certificate.** The optimal certificate is the values and a dual solution. `check-certificate` accepts it. Six damaged copies are refused, each with its reason: `:infeasible-point`, `:duality-gap`, `:dual-sign`, `:stationarity` and `:malformed` twice.
3. **Infeasible.** The same plan with an order for 35 tables. The answer is `:infeasible` with Farkas multipliers: the rows times the multipliers add up to `0 <= -70/3`. `infeasible-core` returns an irreducible core: the wood limit, the shelf contract, the order and the lower bound of chairs. Bounds are rows too. Without any one of the four, the rest can hold. The feasible plan has no core.
4. **Unbounded.** The plan without its capacity rows. The certificate is a feasible point and a ray (make more chairs for ever). The same certificate is refused against the plan with capacity rows (`:not-a-ray`).
5. **Conditions and restarts.** A product of two variables in a constraint is an `optimize-syntax-error` with the offending form and a reason. With no backend, `solve` signals `optimize-no-backend`, and a handler that calls `use-backend` gets the answer. An integer variable on a backend without `:integer` (the Cassowary backend; the simplex backend has it since 0.2.0, section 16) signals `optimize-unsupported` (missing `:integer`). `:budget 1` returns a `:budget` solution; a handler for `optimize-budget-exceeded` (not an error) that calls `(store-value 100)` lets the solve go on to the optimum.
6. **Solve times.** Generated problems, feasible and bounded by construction, from 5 variables by 5 constraints to 60 by 80 (200 rows with the bounds): status, iterations, solve time and the time `check-certificate` takes.
7. **Strengths and `:lex`.** Twelve hours of one machine for three people: the length of the day is required, Ana needs 6 hours (`:strong`), Ben needs 5 (`:medium`), Cy wants 8 with the weight 1000000 and Ana wants 9 (both `:weak`). The answer is 6, 5 and 1: Cy's heavy wish gets the hour that is left before Ana's light one, and none of Ben's. `solution-violations` is `((cy-wants-8 . 7) (ana-wants-9 . 3))`, `problem-violation-totals` is `(0 0 7000003)`. With the stronger wishes taken out (`restrict-problem`) the heavy weak wish wins inside its level. Required rows that cannot hold are still `:infeasible`. A `:lex` objective answers with one number per objective, `(10 10)`, and a weak wish comes before both objectives: `(10 6)`. Each problem is solved twice: by the simplex backend, which has neither `:strengths` nor `:lex` and is run by the protocol's stages, and by the Cassowary backend natively. Status, values, totals and objectives are the same.
8. **A layout session** (ui-protocol's case). A window with a row of three panels, nav, main and side, each a `left` and a `width` variable. Required: the edges are chained with a gap of 8, the row fills the window, minimum widths. `:medium`: nav and side are equally wide. `:weak`: nav and side would like to be 240 wide. The session runs on the Cassowary backend. `session-problem` is printed once as data. After each `update` the demo prints the delta `((name old new) …)`, which lists only what moved, and draws the row as a line of text.
   - **Window sizes** 1200, 1000, 800, 700, 1000. The window's width is the required constraint `window`, replaced at each size (`remove-constraint`, `add-constraint` with the same id). It is not an edit variable: a suggested value is soft, and a window that is too narrow has to be `:infeasible`, not a wish that lost.
   - **A dragged divider.** `main.left` is an edit variable, `:strong`; each pointer move is one `suggest-value` and one `update`. Side follows nav while there is room, then the equal widths give way to the pointer, then the required minimums stop the divider at 472 while the pointer is at 520. The five moves take 6 pivots.
   - **A window of 600**, too narrow for 120 + 8 + 400 + 8 + 120: status `:infeasible`, an empty delta, the values of the last layout that worked still there. `session-infeasible-core` names seven of the eight required constraints by id, printed with what each means. At 700 the session answers again.
   - **A fourth panel** is added to the running session (two variables, three constraints, the window constraint moved to it) and removed again.
9. **Session conditions and restarts.** `optimize-session-error` with its reason and datum, the session unchanged each time: `:variable-in-use`, `:not-an-edit-variable`, `:unknown-constraint`, `:already-an-edit-variable`. `add-constraint` with an undeclared variable, a used id or an unknown level, and a required edit variable, are `optimize-syntax-error`s that leave the session as it was. `make-session` on a backend that declares `:sessions` and no `:strengths` signals `optimize-unsupported`; a handler that calls `use-backend` gets a session on the Cassowary backend. With no backend, `use-backend` with the simplex backend gives a re-solving session. `(update session :budget 1)` answers `:budget` and keeps the session usable; a handler that calls `(store-value 100)` lets it finish.
10. **Times of the layout case.** Rows of 3, 10, 30 and 100 panels built like the layout: time per pointer move on a Cassowary session and on a re-solving session of the simplex backend, both ending on the same `session-problem` with the same status and violation totals. Then the time of `session-infeasible-core` on each row in a window that is too narrow.
11. **A quadratic objective.** A line through four points by least squares: the objective is data, a sum of `(square …)` forms. `quadratic-form` prints its normal form, `4 intercept^2 + 12 intercept slope + 14 slope^2 - 18 intercept - 36 slope + 25`: a coefficient is the whole coefficient of its product, with no implied 1/2. `problem-requirements` is `(:linear :quadratic)`. The qp backend answers `y = 9/10 + 9/10 x` with the residual 7/10, as rationals; the reference backend gives the same point. With the required row `slope >= 1` the answer is `3/4 + x` and the row's dual is 1; the demo prints the gradient at the point next to the rows times the duals, which are equal. A projection: the point of a triangle nearest to (3, 3) is (2, 1), with the dual -2 on the one tight row.
    - **The KKT certificate** has the 0.1.0 shape, values and duals. `check-certificate` accepts it and refuses six damaged copies: `:infeasible-point`, `:duality-gap` (a feasible, worse point with the same gradient), `:stationarity` (a point on the same row with another gradient; a dual doubled; no duals) and `:dual-sign`.
    - **Unbounded without curvature.** `(x - y)^2 - x - y` falls for ever along `x = y`: the answer is `:unbounded` with the point (0, 0) and the ray (1, 1). The demo prints the sum that shows the ray has no curvature. The ray (2, 1) also goes downhill, has the curvature 1 and is refused (`:not-improving`).
12. **Squared against absolute levels.** Three panels in a width of 340, each would like 150 (`:weak`): 110 too many. With `:violation :absolute` the whole error lands on one row (`a = 40` on the simplex and qp backends, `c = 40` on Cassowary: the total 110 is what is optimal, the row is the backend's choice). With `:violation :squared` it is spread evenly, 110/3 a row, the same on the qp backend and the reference backend; `problem-violation-totals` is then `(0 0 12100/3)` while `solution-violations` stays the plain amounts. With the weights 1, 2, 3 the errors are 60, 30 and 20: weight times error is the same on every row. `problem-requirements` is `(:linear :strengths)` for the absolute problem and `(:linear :strengths :quadratic)` for the squared one, which the qp backend solves through the protocol's stages.
    - **A kind per level.** A form of three rows whose labels cannot all be aligned (`:medium`) and whose labels and fields have preferred widths (`:weak`). All absolute: one clean break, labels 90, 90, 120. `((:weak :squared))`: alignment stays absolute, its total still 30, and the squared weak level puts the middle label at 95. `:squared`: the misalignment itself is spread, 15 and 15, label 105.
    - **`:lex` with quadratic members.** The first objective is 0 on a whole line, the second picks the point (20/3, 10/3) on it: objectives `(0 200/3)`, requirements `(:linear :lex :quadratic)`.
13. **The layout with squared wishes.** The layout of section 8 with a third weak wish (main would like 600) and `:violation ((:weak :squared))`, on a re-solving session of the qp backend. Window sizes 1200, 1000, 790, 700: each update's delta and the row, and under it the same layout with absolute wishes on a Cassowary session. Squared, the three wishes are off by the same amount (104/3, 32, 102) until the required minimums stop nav and side at 120. A window of 600 is `:infeasible` on both, with the same core. A dragged divider (an edit variable at `:strong`, an absolute level) gives the same layout on both. After the drag the squared layout is back at 208, 568, 208; the absolute one, 192, 600, 192 before the drag, is now 240, 504, 240, another optimum with the same total.
14. **Not convex, not quadratic: conditions and restarts.** `(:minimize (* x y))` is a problem like any other, with the requirement `:nonconvex`. `problem-convex-p` returns NIL, the objective's index and the direction `((x . -1) (y . 1))`; the demo prints the one sum that proves it, `1 x (-1) x (1) = -1`. `solve` signals `optimize-non-convex`, an `optimize-unsupported` with missing `(:nonconvex)`, and offers `use-backend` and `use-value`: a handler that calls `use-value` with a convex problem gets that problem's answer. An `:optimal` claim against the non-convex problem is `:unsupported`. A problem that requires `:quadratic` on the simplex or the Cassowary backend signals `optimize-unsupported` (missing `(:quadratic)`), and `use-backend` with a qp backend gives the answer. `make-session` on the Cassowary backend with a squared level is refused the same way, and so is the change that would make `:quadratic` required (`add-edit-variable` at a squared level), which leaves the session as it was. `(square (square x))`, `(* x y (- x x))` and `(expt x 2)` are `optimize-syntax-error`s; a quadratic term in a constraint is one too, unless it cancels. `:budget 1` on the qp backend answers `:budget`, and `(store-value 100)` lets it finish.
15. **Times of the exact QP backend.** N panels share a width, with a required minimum each and a weighted preferred width each (`:weak`). One `solve` with squared wishes on the qp backend (by stages), next to the same rows with absolute wishes on the simplex and Cassowary backends. Squared and absolute are different problems: what is compared is the cost of an exact answer. An answer by stages has no certificate, so the demo writes the same problem as one quadratic objective, makes the KKT certificate from the values by hand, and `check-certificate` accepts it ("proved"). Then the time per move of a resized window on a re-solving qp session and on a Cassowary session. Then a plain convex problem with no levels: the regions of section 6 and the point of each nearest to a point outside the box, with the time of `check-certificate`.
16. **Integer and Boolean variables.** A van carries 14 kg and five parcels go or stay: one `:boolean` variable each, an integer variable with the range `[0, 1]` and two bound rows in `problem-rows`. `problem-requirements` is `(:linear :integer)`. The relaxation (the same rows, every variable real) takes the anvil and 5/6 of the books for 59/3; `problem-integral-p` names `books`. Branch and bound over exact relaxations answers `:optimal`, anvil and crate, 19, in 10 nodes and 65 iterations (`simplex-backend-nodes`, `simplex-backend-statistics`). `solution-bound` is 19 and `solution-gap` 0. An optimum found by search has no duals; its certificate is the claim `(:feasible :values …)`, which `check-certificate` accepts: it proves the point, and the optimality is the search's word. The same claim with half a parcel is refused, `:not-integral`. The reference backend agrees. An `:integer` variable keeps the bounds it is given: 4 hours a table in 30 hours is 15/2 relaxed and 7 tables.
    - **A relaxation that is already integral.** Four workers, four tasks, one each, at the least cost: the root is the answer, 13 in one node, with duals and the `:optimal` certificate, a full proof that `check-certificate` accepts.
17. **A budgeted run, judged for its purpose.** A knapsack of 25 items on `(make-instance 'simplex-backend :node-limit 40)`: the status is `:feasible`, the objective 507, `solution-bound` 11980/23 (520.87) and `solution-gap` 319/23 (13.87). The answer is the best point found; the bound is what the open nodes prove no point can beat. **No gap tolerance exists in either library: the criteria decide.** `optimize-protocol/acceptance` judges the answer, each time with `explain-judgement` printed: accepted by the default criteria (there is an answer, nothing required is contradicted); accepted within a tenth of the best possible, `(:at-most :relative-gap 0 1/10)`; accepted as worth at least 500, `(:at-least :objective 0 500)`; refused within a thousandth, `(:at-most :relative-gap 0 1/1000)`, with the limit and the measured gap 319/11661 as the reason; refused for a purpose that needs a proof, the goal atom `(:status :optimal)`. The same problem with no limit is `:optimal` at 519 in 483 nodes, 12 more than the limited answer and inside its gap, and both strict purposes accept it.
    - **The protocol's `:budget`** counts simplex iterations over all nodes. `:budget 2000` unhandled answers `:feasible` (518, bound 25512/49); `:budget 200` answers `:budget`, with the root's bound and no point; a handler that calls `(store-value 20000)` lets the same search go on to `:optimal`.
18. **The SAT bridge.** The assignment with a side row, at most 20 hours in all, has a fractional relaxation (161/9). It is solved by branch and bound (21, in 20 nodes) and by sat-protocol's pseudo-Boolean `minimize` on sat-backend-cdcl through `(make-instance 'sat-bridge-backend)`: the same objective, the `:feasible` certificate, no duals. `problem-pseudo-boolean` is printed as data for the van with one more row: the formula, a formula per row by id (the weight row is one pseudo-Boolean at-most, the bound rows are `:true`), the objective over negated literals, and `pseudo-boolean-cost` back to the problem's objective.
    - **Infeasible.** The assignment in at most 7 hours: the bridge answers `:infeasible` without a certificate, and `infeasible-core` on it is sat-protocol's `unsat-core` by row id, `(saw sand glue paint hours)`, irreducible: every task needs a worker and the quickest of each takes 2 hours. Branch and bound gives a Farkas certificate, because the relaxation itself is infeasible.
    - **And back.** `pseudo-boolean-problem` of a sat-protocol formula (two clauses and a pseudo-Boolean at-most) and a `minimize` objective is a 0-1 problem, printed as data; branch and bound finds the cost that sat-protocol's `minimize` finds.
19. **Coarseness relative to an estimate.** A stand-in for a float backend's answer, made with `make-solution … :exact-p nil :accuracy 2`. `answer-facts` has an estimate for each quantity that has one, derived from the problem (`lots` is bounded by 8, the row `machine` by 20), and the width of its interval over it. The default criteria refuse the answer: the explanation names the row `machine`, its coarseness 2, the limit 1, the estimate 20 and the interval `[-20, 60]`, and `judgement-query` lists both wide quantities. The same values with `:accuracy 1/1000` are accepted. `extra` has no upper bound, so it and the objective have no estimate: the last line of every explanation says they are not judged for coarseness. A stated estimate, `(:expected :value extra 10)`, takes `extra` off that line; a stricter limit, `(:coarseness-limit 1/2000)`, refuses the fine answer too.
20. **Integer problems: conditions and restarts.** A problem with a `:real` variable given to the bridge signals `optimize-not-zero-one`, an `optimize-unsupported` with its variable and reason; a handler that calls `use-backend` with the simplex backend gets the answer. `problem-pseudo-boolean` signals it too, and so does an integer with a wider range. A quadratic objective over integer variables is `optimize-unsupported` on the simplex backend and the bridge (missing `:quadratic`) and on the qp backend (missing `:integer`). `:node-limit -1` is a `type-error`.
21. **Times of branch and bound and of the bridge.** Knapsacks of 10, 20 and 30 items, the assignment with its side row, and set covers of 12 elements by 10 sets and 30 by 20: nodes, iterations and time on the simplex backend, and the bridge's time. Where both prove an optimum the objectives are equal. The bridge's run on 30 items is given a budget of 100000 SAT decisions and answers `:feasible`.
22. **Implied bounds.** The layout of section 8 in a window of 800, asked not where the panels go but where they can go. `problem-region` keeps its 8 required constraints of 11. `(implied-bounds layout 'nav.width)` is 120 to 264, `nav.width + side.width` 240 to 384, `main.width - nav.width` 136 to 424, `nav.width / 800` 3/20 to 33/100. Without the constraint `window` the right edge of the row is at least 656 and has no upper side (`nil`): the narrowest window. In a window of 600 the region is empty: `nil nil :infeasible`.
23. **Entailment and its evidence.** `(entails-p layout '(<= nav.width 264))` is true, with multipliers over the row ids; the demo prints the six rows and their sum, `nav.width <= 264`. `check-entailment` accepts the evidence, for the weaker limit 300 too, and refuses it for the limit 200 and for a window of 900 (`:too-weak`) and for `side.width` (`:not-a-combination`). Three tampered copies are refused: `:dual-sign`, `:not-a-combination`, and `:malformed` for a wish named as a reason. `(<= nav.width 200)` is false, with a layout in which nav is 264; that point is refused for a constraint that holds there (`:not-violated`) and when a value in it is changed (`:infeasible-point`). An equality that nobody wrote, the three widths add up to 784, is entailed with a half for each direction. The empty region of a window of 600 entails everything, with the contradiction as evidence; `check-certificate` accepts it too.
24. **Projection.** `(project layout '(nav.width side.width))` eliminates the edges and main: both at least 120, together at most 384. The maximum of 400 for side is not in the result, because the rest implies it. The same window written by somebody else (no edges, one inequality, other units, a redundant rule) has a projection with an `equal` `problem-form`; written for a window of 801 it has not.
    - **An implicit equality.** Three labels, each ending no later than the next and the last no later than the first: projected on the first label and the field, `label.1 - field.left = -8`, and the label's own bound of 90 is said as `field.left >= 98`.
    - **A point and nothing.** At the window of 656 both widths are fixed, `:lower` and `:upper` equal; at 600 the status is `:infeasible` and the result the canonical empty problem.
    - **Integer variables are read as real.** A panel of whole columns of 96, 200 to 500 wide: the projection on the width is 200 to 500, while whole columns give 288 to 480. `(<= width 480)` is not entailed, with 125/24 columns as the counterexample, though it holds for every whole number of columns. `problem-integer-variables` names `columns`: the caller knows which case it is in.
25. **Why a row of a projection holds.** The layout projected on its two dividers has three rows. `entails-p` on the original layout with each of them gives multipliers over the original ids: the last divider's limit of 680 rests on `window` and `min-side`. Without `min-side` it is no longer entailed; without `max-side`, which the evidence does not name, it is.
26. **The region: conditions and restarts.** A backend without `:exact` (a stand-in class that declares `(:linear)`) is refused by all three operations with `optimize-unsupported`, missing `(:exact)`, and a handler that calls `use-backend` gets the answer. An exact backend without duals answers with `nil` for evidence. A constraint with a `:strength` and an unknown name are `optimize-syntax-error`s, found before a backend is looked for. A guide line between four panels on its left and four on its right: eliminating it makes 16 rows. With `:budget 12` `optimize-budget-exceeded` is signalled once; unhandled the answer is `nil :budget`, and a handler that calls `(store-value 100)` gets a result `equal` to the one without a budget. `entails-p` out of budget is `nil nil nil`: the third value says that nothing was decided.
27. **Times of bounds, entailment and projection.** Rows of 3 to 100 panels: `implied-bounds` of a width next to the same two numbers from two `solve`s, `entails-p`, and `project` on two widths. Then dense problems of 4 to 10 variables and as many rows, projected on two variables; the bounds of the two on the result are compared with those on the original.

## Measured

SBCL 2.6.11, Windows, x86-64, from the committed output, one capture for every table. Times in ms. It is from a fresh process on the published versions, optimize-protocol 0.6.0 and optimize-backend-simplex 0.3.0 among them, all from GHCR through `cl-repo`. Each time is from one run on a machine with other work on it, so read the times as approximate. Iterations, pivots and nodes do not depend on the load.

Sections 1 to 6: 0.3 ms at 10 x 10, 8 ms at 20 x 20, 0.09 s at 30 x 40, 0.8 s at 40 x 60 and 3.7 s at 60 x 80. Checking a certificate takes at most 14 ms.

Section 10, a pointer move (one `suggest-value` and one `update`), 4 a move around the divider's place:

```
                     constraints            | cassowary session (300 moves)   | simplex, re-solving
  panels  variables  req strong medium weak | first     ms/move  pivots/move | first     ms/move  moves  agree  times slower
       3          6    7      1      2    3 | 0.084     0.004           0.13 | 0.078     0.084       20  yes            24
      10         20   21      1      9   10 | 1.70      0.014           0.24 | 0.556     0.834       20  yes            60
      30         60   61      1     29   30 | 43.2      0.059           0.31 | 8.34      10.9        20  yes           184
     100        200  201      1     99  100 | 1821      0.760           1.01 | 314       316         12  yes           415
```

"first" is the first `update` of a fresh session, which solves the whole row. The simplex backend stayed under a second per move at every size, so no size was left out.

`session-infeasible-core` (irreducible) on the same rows in a window too narrow for the minimums:

```
  panels  required rows  update    core ids  core time
       3              7  0.056            7  0.208
      10             21  0.417           21  2.54
      30             61  3.51            61  58.0
     100            201  51.6           201  1366
```

A pointer move on a Cassowary session costs about 0.8 ms at 100 panels and one pivot, against about 0.3 s for a re-solve.

Section 15, N panels share a width. Left: squared wishes, one `solve` on the qp backend by stages. Right: absolute wishes, a different problem, on the two linear backends:

```
                       | squared, qp by stages                                      | absolute
  panels   req   weak  | solve     iterations  phase-1  phase-2  at min  proved     | simplex   cassowary
       3     4      3  | 0.036              7        5        2       0  yes        | 0.028     0.029
      10    11     10  | 0.181             17       12        5       3  yes        | 0.111     0.113
      30    31     30  | 4.46              42       32       10       8  yes        | 0.480     0.699
     100   101    100  | 495              131      102       29      27  yes        | 3.85      5.76
     200   201    200  | 7865             257      202       55      53  yes        | 15.9      24.8
     300  not run: the solve at 200 panels took more than 3 s
```

The iterations are `qp-backend-statistics` after the solve: those of the last stage, the squared level. The qp backend is exact and dense, with no factor updates. Its time grows about sixteen times when the row doubles from 100 to 200 panels, and four fifths of its iterations look for a feasible point.

A resized window, one new required width and one `update` per move:

```
          | qp, re-solving, squared            | cassowary session, absolute |
  panels  | first     ms/move  moves  proved   | first     ms/move  agree    | times slower
       3  | 0.057     0.033       10  yes      | 0.015     0.009    yes      |            4
      10  | 0.196     0.182       10  yes      | 0.087     0.021    yes      |            9
      30  | 4.58      4.89        10  yes      | 0.633     0.059    yes      |           84
     100  | 515       494          8  yes      | 5.50      0.234    yes      |         2111
     200  | not run: one solve took more than 1 s
```

A squared layout re-solved by the qp backend is interactive up to about 30 panels (5 ms a move) and not at 100 (0.5 s a move). A session that keeps a quadratic problem between changes is not in this slice.

A plain convex problem, no levels (the regions of section 6, the nearest point to one outside the box):

```
  variables  constraints  rows  status    iterations  phase-1  phase-2  duals  solve       check
          5            5    15  :OPTIMAL           6        0        6      4  0.1 ms      0.0 ms
         10           10    30  :OPTIMAL           9        0        9      7  0.2 ms      0.0 ms
         20           20    60  :OPTIMAL          40       22       18     10  6.4 ms      0.1 ms
         30           40   100  :OPTIMAL          23        0       23     18  24.9 ms     0.2 ms
         40           60   140  :OPTIMAL          25        0       25     23  103.8 ms    2.4 ms
         60           80   200  :OPTIMAL          31        0       31     29  102.5 ms    0.4 ms
```

Checking a KKT certificate takes at most 2.4 ms. The objectives differ from section 6's (a distance here, a linear one there), so the two tables are not a race.

Section 21, 0-1 problems on the exact simplex backend (branch and bound) and on the SAT bridge:

```
                                    | branch and bound                                    | SAT bridge
  problem                 vars rows | status     objective  nodes  iterations  time       | status     objective  time
  knapsack, 10 items        10   21 | :OPTIMAL   220           39         523  0.7 ms     | :OPTIMAL   220        1.6 ms
  knapsack, 20 items        20   41 | :OPTIMAL   424          207        7323  17.9 ms    | :OPTIMAL   424        1005.4 ms
  knapsack, 30 items        30   61 | :OPTIMAL   661           55        2649  8.5 ms     | :FEASIBLE  636        3754.7 ms
  assignment 4x4, hours     16   41 | :OPTIMAL   21            20         481  2.3 ms     | :OPTIMAL   21         0.8 ms
  set cover, 12 by 10       10   32 | :OPTIMAL   29             1          19  0.1 ms     | :OPTIMAL   29         0.1 ms
  set cover, 30 by 20       20   70 | :OPTIMAL   57            21        3049  181.3 ms   | :OPTIMAL   57         3.0 ms
```

Branch and bound proves a knapsack of 30 items in 9 ms. The bridge needs 1.0 s for 20 items, and on 30 items it holds 636 of the optimal 661 when its 100000 decisions are spent, after 3.8 s; without a budget it was stopped by hand after a minute ([optimize-protocol#18](https://github.com/egao1980/optimize-protocol/issues/18)). A row with large weights is hard for a SAT encoding and easy for a relaxation. Rows of ones are the other way round: the set cover of 30 by 20 takes the bridge 3 ms and branch and bound 180 ms, 9 ms a node, because every node is solved cold. No HiGHS run is in this table: `optimize-backend-highs` 0.1.0 does not declare `:integer` ([optimize-backend-highs#4](https://github.com/egao1980/optimize-backend-highs/issues/4)).

Section 27, the region of a problem. Times in ms, one run each:

```
                | implied-bounds     | two solves         | entails-p  project
  panels  rows  | iterations  time   | iterations  time   | time       time
       3     7  |          9  0.010  |         15  0.026  | 0.007      0.039
      10    21  |         23  0.034  |         43  0.107  | 0.090      1.92
      30    61  |         63  0.217  |        123  0.502  | 0.199      0.520
     100   201  |        203  4.71   |        403  9.64   | 4.57       8.82

  variables  constraints  kept  rows of the result  project
          4            4     2                   4  0.2 ms
          5            5     2                   5  0.6 ms
          6            6     2                   5  1.6 ms
          7            7     2                   4  11.9 ms
          8            8     2                   5  9.7 ms
          9            9     2                   4  54.3 ms
         10           10     2                   4  226.4 ms
```

The two optimisations of `implied-bounds` share one search for a feasible point, so it takes about half the iterations of two solves. A layout is sparse and its edges go through equalities: projecting 200 variables on two takes 9 ms. The dense problems are the hard case for elimination.

## Issues found

- **[egao1980/optimize-backend-simplex#3](https://github.com/egao1980/optimize-backend-simplex/issues/3).** Solve time grows steeply with size: 60 variables by 80 constraints takes 3.7 s for 808 iterations. The demo stops at 60 x 80.
- **[egao1980/optimize-backend-cassowary#1](https://github.com/egao1980/optimize-backend-cassowary/issues/1).** The first `update` of a Cassowary session is slower than a from-scratch solve by the simplex backend, and grows faster: 43 ms against 8 ms at 30 panels, 1.8 s against 0.3 s at 100 panels (776 pivots on a tableau of 400 rows by 1000 columns). Opening a window with a large layout pays this once.
- **[egao1980/optimize-backend-cassowary#2](https://github.com/egao1980/optimize-backend-cassowary/issues/2).** `session-infeasible-core` on the Cassowary backend takes 1.4 s at 100 panels. The backend gives no Farkas certificate, so the protocol's default method starts from every row and drops them one by one.
- **[egao1980/optimize-backend-qp#2](https://github.com/egao1980/optimize-backend-qp/issues/2).** A row of 100 panels with squared wishes takes 0.5 s and one of 200 panels 7.9 s, where the simplex backend needs 4 and 16 ms for the absolute problem. Of the 257 iterations at 200 panels, 202 are phase 1: the search for a feasible point takes one iteration per row although the rows are one equality and simple lower bounds. The demo stops at 200 panels and runs the session up to 100.
- **[egao1980/optimize-protocol#11](https://github.com/egao1980/optimize-protocol/issues/11).** A solution of a problem with a squared level has no duals and no certificate, as in 0.2.0, so the optimum of the least-squares layout cannot be checked from the answer alone. The demo proves it through a second formulation and a certificate made by hand.
- **[egao1980/optimize-protocol#18](https://github.com/egao1980/optimize-protocol/issues/18).** A knapsack of 30 Boolean items with weights of 10 to 49 does not finish on `sat-bridge-backend` (stopped after a minute; 1.0 s at 20 items), where branch and bound takes 9 ms. The demo gives that run a budget of 100000 decisions and prints the `:feasible` answer.
- **[egao1980/optimize-backend-simplex#3](https://github.com/egao1980/optimize-backend-simplex/issues/3) and [#4](https://github.com/egao1980/optimize-backend-simplex/issues/4)** again: a set cover of 20 sets and 30 rows takes 180 ms for 21 nodes, because each node is solved from the start.
- **[egao1980/sat-protocol#25](https://github.com/egao1980/sat-protocol/issues/25).** sat-protocol's `minimize` cannot resume a run that returned with a model, so `store-value` on the bridge starts a new `minimize` with the whole allowance and the best model as its hint: the work is not shared. The budgeted bridge run of section 21 is therefore one run with one budget, and the resumed search of section 17 is shown on the simplex backend only.
- **[egao1980/optimize-backend-highs#4](https://github.com/egao1980/optimize-backend-highs/issues/4).** `optimize-backend-highs` 0.1.0 does not declare `:integer`, so section 21 has no HiGHS column.

No step was worked around.

## On HiGHS

[`highs/`](highs/) runs the same plan and the same generated problems on **optimize-backend-highs 0.1.0**, the native HiGHS solver (slice OP5a): answers in doubles turned into rationals and proved by `check-certificate`, solve times next to the exact simplex, a 15000-variable problem, an answer the checker refuses, and the missing native library with its restart. It is a separate system, so this tour needs no native library. See its [README](highs/README.md).

## On OSQP

[`osqp/`](osqp/) runs the quadratic side on **optimize-backend-osqp 0.1.0**, the native OSQP solver (slice OP5b): answers in doubles with a stated accuracy, judged by the acceptance criteria of optimize-protocol 0.4.0, the least-squares layout of section 15 up to 1000 panels next to the exact QP backend, linear problems next to HiGHS and the exact simplex, and `osqp-not-converged` with its restarts `continue` and `accept-answer`. It is a separate system too. See its [README](osqp/README.md).

## Heuristic search

[`heuristic/`](heuristic/) runs **optimize-protocol 0.7.1** on **optimize-backend-local-search 0.1.1** (slice OP8): a black-box objective that this tour's exact simplex backend refuses and local search solves, an anytime run watched, stopped by acceptance criteria and resumed, the same seed giving the same run, a heuristic answer judged against the exact optimum that branch and bound proves here, the three strategies on one landscape, and the conditions and restarts of a run. It is a separate system too. See its [README](heuristic/README.md).
