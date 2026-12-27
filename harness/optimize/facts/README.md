# Optimisation from facts: a layout stated as Datalog rules, re-solved by fact deltas, explained when it cannot hold, and asked what it allows

`harness-demos-optimize-facts` runs **optimize-protocol/logic** of **optimize-protocol 0.11.0** (it was `logic-protocol/optimize` in logic-protocol 0.9.0; slice OP4, [cl-stack#1135](https://github.com/egao1980/cl-stack/issues/1135)), on **logic-protocol 0.10.0**, **logic-backend-datalog 0.8.1**, **optimize-backend-cassowary 0.1.1** and **optimize-backend-simplex 0.4.0**. Section 9 asks the region of a problem built from facts (slice OP7, [cl-stack#1143](https://github.com/egao1980/cl-stack/issues/1143)). The contract is in [cl-stack/docs/capabilities/optimize.md](https://github.com/egao1980/cl-stack/blob/main/docs/capabilities/optimize.md), section "OP4 contract".

An optimization problem is three relations in a logic program's model: `(:variable N K)`, `(:row F K REL RHS [LEVEL [WEIGHT]])` and `(:term F K N J C)`. Rules derive them from the application's facts, so which constraints hold now is whatever the rules derive now. A fact session keeps an optimize-protocol session in step with the program: facts go in, the delta of the model becomes a list of changes to the session, the session solves again and returns the values that moved. When the required rows cannot hold, the core is explained with the program's own proofs, down to application facts and rules.

It is its own system in its own directory, like [`../highs/`](../highs/) and [`../osqp/`](../osqp/). Every number comes from the run, and 110 results are compared with their expected values; only the times of section 8 differ between runs. The code is in [`src/demo.lisp`](src/demo.lisp).

[`demo-output.txt`](demo-output.txt) is from a fresh process on the published versions: all five systems from GHCR through `cl-repo`, logic-protocol 0.10.0 and optimize-protocol 0.11.0 among them.

## Run

```bash
cd harness/optimize/facts
cl-repo run -- ros +Q run -- --non-interactive --eval '(require :asdf)' \
  --eval '(asdf:load-system :harness-demos-optimize-facts)' \
  --eval '(uiop:quit (if (harness-demos-optimize-facts:run-demos) 0 1))' > demo-output.txt 2>&1
```

It needs Roswell with SBCL and `cl-repo`, and optimize-protocol 0.11.0 on the registry. On Windows the launcher is `cl-repo.cmd`: put the three forms in a file and pass it with `--load` in place of the `--eval` options. An earlier run on Windows took 70 seconds, with `cl-repo` starting and the systems loading included; 12 of them were the irreducible core of 500 panels in section 8.

The `harness-demos` workflow does not run this project, for the reason given in [`../highs/README.md`](../highs/README.md).

## What each section shows

1. **A layout stated as rules.** 17 application facts: three panels, which are visible, their minimum widths, the window's width, a mode, and a preferred width with a weight per mode and panel. 8 rules derive the problem: a width per shown panel, a minimum per panel, one row that fills the window, and a `:weak` preference per panel in the current mode. A variable and a row are named by a pair of constants (`width sidebar`, `min-width sidebar`), so one rule states a constraint for every panel. `problem-facts` prints the 19 derived facts: 3 variables, 7 rows (3 soft) and 9 terms.
2. **A fact session.** `make-fact-session` on the Cassowary backend reads and checks the vocabulary and does not solve. `update-facts` with no facts solves: editor 500, preview 180, sidebar 220 in a window of 900. `fact-session-problem` is printed as the optimize-protocol problem it is. `variable-symbol`, `variable-key`, `row-symbol` and `row-key` map pairs to the bridge's uninterned symbols and back, and `name-facts` gives the same map as facts.
3. **Fact deltas.** Four steps through `update-facts`, each printing the changes made to the session, the values that moved and the status. Hiding the preview (one fact retracted) removes its variable and its two rows and rebuilds the row `fill window`; the rows of the other panels are not in the list, because untouched rows are not rebuilt. Resizing the window (one fact retracted, one asserted) rebuilds one row. Showing the preview again brings its rows back under the symbols they had. Changing the mode replaces two soft rows and leaves the editor's, which prefers the same width in both modes. After the four deltas `fact-session-facts` is `equal` to `problem-facts`.
4. **An impossible layout.** The window shrinks to 600 against minimum widths of 650. The status is `:infeasible`, no condition is signalled, and the last values stay. `explain-core` gives the irreducible core, four rows, and `core-explanation-text` prints each row with the application facts under its proof. `core-explanation-base-facts` names 10 of the 17 application facts and `core-explanation-rules` 5 of the 8 rules: no mode and no preference is among them. One of the named facts, `(visible preview)`, is retracted and the session recovers without being rebuilt.
5. **Integer and Boolean variables.** Which optional panels fit a side strip of 400, and how many buttons: `:boolean` and `:integer` variables from facts, the integer's bounds as rows, and an `:objective` argument built from a query of the same program with each variable written as its pair. On the simplex backend the answer is the minimap and the terminal, worth 13; the demo tries all 25 choices that fit and finds the next best worth 12. A fact delta raises the budget to 500 and the choice changes to the outline, the terminal and one button, worth 16. The Cassowary backend refuses the same facts with `optimize-unsupported` (missing `:integer`).
6. **Acceptance.** `optimize-protocol/acceptance:judge` with `:facts (name-facts fs)` and one criteria rule that speaks of a pair: the editor is `:cramped` when the measured value of the variable named `width editor` is below a limit. An editor of at least 300 is accepted; at least 400 is refused, and the explanation prints the measured width and the name fact that tied it to the pair.
7. **A wrong fact, and the answer as facts.** A second `:variable` fact for the editor: `logic-optimize-error` with the reason `:conflicting-variable` and both facts. Not handled, the session is as it was, and `synchronize` has nothing to change once the fact is retracted. Handled with the restart `keep-reflected` (0.11.0), the session keeps its variable and leaves the new fact out; `fact-session-left-out` names it. Then a row whose right-hand side is not a number, with its term, handled with the restart `continue`: two conditions (`:malformed-fact`, then `:unknown-row` for the term that lost its row), and the session goes on with the good facts. The next delta puts the row right; the term, which that delta does not mention, is tried again and comes in with it. Last, `value-facts` are asserted into a second program whose own rules read them (`roomy`, `tight`).
8. **Measured.** The rules of section 1 over 10, 100 and 500 panels on the Cassowary backend: `make-fact-session`, the first solve, a one-fact delta, the narrowing that makes the layout infeasible, and `explain-core` with and without `:minimal`.
9. **The region of a problem from facts.** `(fact-session-problem fs)` is an ordinary problem, so optimize-protocol 0.6.0 can be asked what its required rows allow. `variable-symbol` names the variables in the question; `variable-key` and `row-key` turn the answer back into pairs. In the window of 900 the session's editor is 500 wide; `implied-bounds` says it can be 300 to 550. `entails-p` proves that it is never wider than 550, and the evidence names three rows, `fill window`, `min-width preview` and `min-width sidebar`; under each the demo prints the application facts its proof rests on (`logic-protocol:explain`, `proof-base-facts`). `project` on the sidebar and the editor says 750 together, with the preview eliminated. Hiding the preview (one fact) widens the range to 700: the old evidence is refused on the new problem, `:malformed`, because it names a row that is gone, and the claim is now false, with a layout that shows it. In a window of 450 the region is empty, and the contradiction names the same rows as `explain-core`.

## Measured

SBCL 2.6.11, macOS, Apple silicon, other work running beside it, from the committed output. One run each, wall-clock.

```
  panels  facts  vocabulary  make         first        delta        narrow       any core     core          core rows  base facts
      10     42          61  0.1 ms       0.0 ms       0.1 ms       0.1 ms       0.2 ms       0.4 ms               10          28
     100    402         601  1.2 ms       2.1 ms       0.8 ms       1.8 ms       2.7 ms       80.6 ms             100         298
     500   2002        3001  6.5 ms       49.1 ms      5.7 ms       29.9 ms      20.8 ms      8337.4 ms           500        1498
```

A one-fact delta at 500 panels, which removes a variable and two rows and rebuilds a row of 499 terms, takes 6 ms and its solve is included. `make-fact-session` over 3001 derived facts takes 7 ms. The irreducible core takes 8.3 s at 500 panels where a core that need not be irreducible takes 21 ms, and here the two are the same 500 rows.

## What the demo found

- **The irreducible core is cubic in the size of the core.** `(explain-core fs)` takes 0.08 s for a core of 100 rows and 8.3 s for 500. The time is in `(optimize-protocol:session-infeasible-core session :minimal t)` on the Cassowary backend, not in the proofs: `(explain-core fs :minimal nil)` takes 21 ms at 500 panels. Section 8 prints both. Still so with optimize-protocol 0.10.0 and optimize-backend-cassowary 0.1.1, whose work the minimal core is.
- **After `continue`, a repair by delta leaves the dependents out.** The term left out with its malformed row is still in the program. A repair of the row through `update-facts` carries only the row in its delta, so the session gets a row with no terms (`0 <= 210`), without a condition. The contract says so (`synchronize` offers the left-out facts again), and section 7 repairs with `logic-protocol:update` and `synchronize`. The same in 0.9.0 as published.
- **A session gives values, not a solution.** `judge` takes a solution, so the answer of a fact session is judged by solving `fact-session-problem` once more with `solve`. Section 6 does that on the simplex backend and checks that the two answers agree, which holds because the optimum is unique. The same in 0.9.0 as published.

The first run of this demo was on the checkout of logic-protocol 0.9.0 before it was published. The published version gave the same output but for the times of section 8, and the demo needed no change: it prints the reason and the facts of a `logic-optimize-error`, not its report text, and no section removes a variable that a constraint added directly to the session mentions (refused with `:variable-in-use` in the published version).

With optimize-protocol 0.10.0 the demo names `optimize-protocol/logic` and binds `logic-protocol:*logic-backend*`, on which the judge of section 6 now runs. Every result is the same.

No step was worked around.
