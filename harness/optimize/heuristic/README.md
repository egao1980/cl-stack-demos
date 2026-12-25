# Heuristic optimization: a black box solved by local search, a run that is watched, stopped by acceptance criteria and resumed, and an answer judged against an exact bound

`harness-demos-optimize-heuristic` runs **optimize-protocol 0.7.1** (anytime runs, black-box objectives, moves, seeds, acceptance as the stop condition) on **optimize-backend-local-search 0.1.1** (hill climbing with restarts, simulated annealing, late acceptance), with **optimize-backend-simplex** for the exact bounds (slice OP8, [cl-stack#1156](https://github.com/egao1980/cl-stack/issues/1156)). The contract is in [cl-stack/docs/capabilities/optimize.md](https://github.com/egao1980/cl-stack/blob/main/docs/capabilities/optimize.md), section "OP8 contract".

A heuristic search proves nothing, and the demo shows what it gives all the same: a point the protocol checked, the status `:feasible`, a run that can be stopped after any step and continued, the same run for the same seed, and "good enough" decided by the caller's acceptance criteria, against a bound when someone has one. It never says `:optimal` or `:infeasible`.

It is its own system in its own directory, like [`../highs/`](../highs/), [`../osqp/`](../osqp/) and [`../facts/`](../facts/). Every number comes from the run, and 70 results are compared with what they must be (statuses, reasons, the laws of a run, the judgements); only the two columns marked "measured" in section 8 differ between runs. The demo uses exported symbols only. The code is in [`src/demo.lisp`](src/demo.lisp).

[`demo-output.txt`](demo-output.txt) is from a fresh process on the published versions, all from GHCR through `cl-repo` 0.41.0: optimize-protocol 0.7.1, optimize-backend-local-search 0.1.1 and optimize-backend-simplex 0.4.0. The `.asd` asks for optimize-backend-simplex 0.3.0 or newer, and 0.4.0 was the newest on the day of the run. On 0.3.0 the output is the same line for line but for the version in the first line and the times.

## Run

```bash
cd harness/optimize/heuristic
cl-repo run -- ros +Q run -- --non-interactive --eval '(require :asdf)' \
  --eval '(asdf:load-system :harness-demos-optimize-heuristic)' \
  --eval '(uiop:quit (if (harness-demos-optimize-heuristic:run-demos) 0 1))' > demo-output.txt 2>&1
```

It needs Roswell with SBCL and `cl-repo`. On Windows the launcher is `cl-repo.cmd`: put the three forms in a file and pass it with `--load` in place of the `--eval` options. The demo itself takes two to three seconds; the command took 97 seconds in the committed run, with `cl-repo` starting and the systems loading included. There is no native library.

The `harness-demos` workflow does not run this project, for the reason given in [`../highs/README.md`](../highs/README.md).

## What each section shows

1. **A black-box objective.** A delivery round over seven stops on a street grid. Its length is a Lisp function of the order, and the objective is that function, whole: `(:minimize (:function round-length (p1 … p7)))`. The search starts from the listed order (`:hint`) and its only moves swap two positions (`:moves (:swap)`), so every point it looks at is a round. The exact simplex backend refuses the call with `optimize-unsupported`, missing `(:black-box :moves)`; a handler takes the restart `use-backend` to local search, which answers `:feasible`, `solution-proven-p` false, a round of 30 blocks from one of 46. `check-certificate` accepts its `(:feasible :values …)` certificate. The function was called 406 times: once in each of the 400 steps and once more for each of the 6 incumbents. The demo then tries all 5040 orders: 30 is the shortest, which the search cannot know.
2. **An anytime run watched.** What to put on a cart: ten Boolean choices, an integer number of sacks, two rows. `make-run` searches nothing (`run-steps` 0, the answer `:budget`, `run-reason` `nil`). `advance` with a budget of 150, with `on-improve` printing each incumbent with its step: ten of them, from the empty cart to one worth 91/2. A second `advance` of 250 steps continues the same run and finds one more, worth 46. `run-steps`, `run-improvements` and `local-search-statistics` (steps, accepted moves, improvements, restarts) are printed.
3. **Stopped by acceptance criteria, then resumed.** The round again. With no facts `advance-until-accepted` takes the default criteria, which accept the first feasible answer: the listed order, 46 blocks, at step 1. The purpose is a fact, `(:at-most :objective 0 36)`, and `advance-until-accepted` stops the run at step 9 with the reason `:accepted`; the judgement's explanation is printed. A stricter purpose, at most 30 blocks, takes the same run from step 9 to step 15. A new run asked the stricter purpose at once also stops at step 15 with the same round: the run that was stopped and resumed is the run that was never stopped. A purpose no round meets, at most 29 blocks, ends on the budget with the reason `:budget`, and the explanation names the limit and the measured objective that contradicts it.
4. **The same seed, the same run.** Seed 7 for 300 steps, twice: `equal` values, objective, incumbents with their steps, and statistics. The budget split in two advances, 120 and 180, gives the same again. Seed 8 is another run with another answer of the same worth. No seed is the seed 0.
5. **A heuristic answer judged against an exact bound.** The simplex backend proves the cart's optimum by branch and bound: 49, `:optimal`, its certificate checked. `implied-bounds` of the objective on the same backend gives the cheaper bound of the relaxation, 345/7, which the demo confirms by solving the problem with every variable real. The run gets 49 as its `:bound`; `advance-until-accepted` with `*bounded-criteria*` and `(:at-most :relative-gap 0 1/10)` stops at step 136 with a cart worth 91/2, `solution-bound` 49, `solution-gap` 7/2, and the facts `(:measured :gap 0 7/2 7/2)` and `(:measured :relative-gap 0 1/13 1/13)`. The same answer is refused for a relative gap of 1/100, with the explanation. Without a bound the same answer has no gap fact: the default criteria accept it under the limit of 1/100 (nothing measured contradicts it) and `*bounded-criteria*` refuse it with `no (:measured :gap 0 ?lo ?hi)` and `no (:status :optimal)`. A proven answer passes the bounded criteria (0.7.1): the simplex backend's 49, with its measured gap of 0, and its `:optimal` answer to the cart with a `(:lex …)` objective (the most worth, then the fewest things to load: `(49 5)`), which has no gap and is accepted for its status, `held (:bounded)`. A table shows both beside the refused heuristic answer. The bounded run, advanced 3000 more steps for the stricter purpose, ends on its budget with a cart worth 97/2, a relative gap of 1/97, and says so.
6. **The three strategies on one landscape.** The height along a path of twelve places with two hollows, a black box; the same seed and 600 steps for hill climbing without and with restarts, annealing at the default temperature and at a temperature of the size of the rises, and late acceptance with a history of 20 and of 100. A table of the height reached, the statistics, and how many of 20 seeds reach the lowest place: 0, 18, 0, 19, 9 and 20.
7. **Failure paths.** (a) A problem without a point ends as `:budget` with no values; `run-nearest` gives the nearest point and the row it breaks; the simplex backend says `:infeasible`, proven. (b) An advance that nothing would end signals `optimize-unlimited-run`, and the handler gives it a budget with `store-value`. (c) `on-improve` invokes `stop-run`: the reason is `:stopped` at step 7, and the run advanced again goes on to step 407. (d) A bound of 20 that the incumbent beats: `optimize-refuted-bound` with its bound, objective and run, the restarts `continue` and `use-value`; after `continue` the run has no bound, and the bounded criteria do not take its answer. (e) `implied-bounds` on the heuristic backend is refused with `optimize-unsupported`, missing `(:exact)`; `use-backend` takes the question to the simplex backend. (f) The bound of 20 given to an answer in hand, `(solution-with-bound answer 20)`, where the answer is `:feasible` and worth 46: `optimize-refuted-bound` again (0.7.1), its run reader `nil`. `continue` gives the answer with no bound, `use-value` with the proven 49 gives a gap of 3. The proven answer given the same bound signals nothing and is returned as it is.
8. **Times.** Steps per second on the round, the cart and generated knapsacks of 10, 100 and 1000 Booleans, their numbers drawn from the protocol's seeded generator. The steps, answers and incumbents are the same in every run; the seconds and the rate are measured.

## Measured

SBCL 2.6.11, Windows, x86-64, other work running beside it, from the committed output. One run each, wall-clock.

```
                                                               |   measured     measured
    problem                             steps  answer improved |    seconds steps/second
    the round, 7 stops, a black box     20000 30             6 |      0.139       144001
    the cart, 11 variables, 2 rows      20000 97/2          13 |      0.162       123704
    a knapsack, 10 Booleans, 1 row      20000 73            10 |      0.114       175133
    a knapsack, 100 Booleans, 1 row     20000 910           60 |      1.110        18022
    a knapsack, 1000 Booleans, 1 row     2000 5429         351 |      1.663         1202
```

A step costs in proportion to the variables and the terms of the rows: about 6 µs at 10 variables, 55 µs at 100 and 0.8 ms at 1000 in this run. The rates depend on what else the machine does: another run of the same versions a few minutes before was 1.6 times as fast on the two larger knapsacks.

## What the demo found

- **A condition's report prints object addresses.** The reports of `optimize-unsupported`, `optimize-unlimited-run` and `optimize-refuted-bound` name the backend or the run as an unreadable object with its address (`The backend #<SIMPLEX-BACKEND {1102C23BF3}> lacks :BLACK-BOX for this problem`), which differs in every process. The demo prints the type of each condition and its readers instead.
- **The relative gap is relative to the answer, not to the optimum.** `(:measured :relative-gap 0 …)` is the gap over `max(1, |objective|)` of the answer: 7/2 over 91/2 is 1/13, where the gap over the bound of 49 would be 1/14. The contract says so. Section 5 states the purpose in those words and checks the division.
- **Hill climbing at its defaults does not reach the cart's optimum.** With seed 1 the cart stays at 97/2 against the optimum of 49 after 3136 steps (section 5) and after 20000 (section 8). That is what a heuristic does, and the demo says it: the purpose with a relative gap of 1/100 ends on the budget, not accepted.
- **`cl-repo` resolved optimize-backend-simplex 0.4.0.** The floor in the `.asd` is 0.3.0 and a fresh resolution takes the newest published version. The committed output is from 0.4.0; the same demo on 0.3.0 gives the same output.

No step was worked around.
