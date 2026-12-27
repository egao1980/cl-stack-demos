# Quint models demo: CDCL trace hook, session traces, DRed traces

`harness-demos-quint-models` shows batch 3 of the verification epic ([cl-stack#615](https://github.com/egao1980/cl-stack/issues/615)). Three libraries got a formal model this round. Each model is a spec-protocol `defspec`, which gives you a CLOS class and a Quint module. Each also ships frozen `quint run --mbt` traces that are replayed against the real code:

- **sat-backend-cdcl 0.4.0** ([PR #8](https://github.com/egao1980/sat-backend-cdcl/pull/8)): a new `:trace-hook` initarg and a model of the CDCL search.
- **sat-protocol 0.6.0** ([PR #17](https://github.com/egao1980/sat-protocol/pull/17)): a model of `sat-session`. `sat-protocol/conformance` has a `session-driver` that replays its traces on any backend.
- **logic-backend-datalog 0.4.3** ([PR #14](https://github.com/egao1980/logic-backend-datalog/pull/14)): a model of DRed incremental maintenance with stratified negation.

Since then the replay code went public: sat-backend-cdcl 0.5.0 (`sat-backend-cdcl/model`, [#9](https://github.com/egao1980/sat-backend-cdcl/issues/9)), logic-backend-datalog 0.5.0 (`logic-backend-datalog/replay`, [#16](https://github.com/egao1980/logic-backend-datalog/issues/16)), and sat-protocol 0.6.1 fixed the session driver ([#18](https://github.com/egao1980/sat-protocol/issues/18)). The demo uses those versions and no test system of either backend.

Everything comes from GHCR, with sat-backend-dpll 0.2.0, spec-protocol 0.3.0 and spec-backend-quint 0.2.2. Every number in [`demo-output.txt`](demo-output.txt) comes from the last run. The run makes 159 self-checks and finds 0 mismatches. Sections 1 and 2 are in [`src/cdcl.lisp`](src/cdcl.lisp), section 3 in [`src/sessions.lisp`](src/sessions.lisp), section 4 in [`src/dred.lisp`](src/dred.lisp), section 5 and `run-demos` in [`src/quint.lisp`](src/quint.lisp), and section 6 in [`src/maps.lisp`](src/maps.lisp).

## Run

```bash
cd harness/quint-models
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-quint-models")' \
  --eval '(harness-demos-quint-models:run-demos)' > demo-output.txt 2>&1
```

You need SBCL and `cl-repo`. The run takes about 20 s, mostly loading. Section 5 and the last part of section 6 also need `quint` on `PATH` (0.33 here) and are skipped without it. It only runs `quint run`, about 2 s in total. It doesn't start Apalache or TLC, and no Java process.

### How the demo reaches the traces

- **sat-protocol**: everything is public. `sat-protocol/conformance` exports `session-driver`, `read-session-traces` and `replay-session-traces`, and the traces ship in the package.
- **sat-backend-cdcl**: `sat-backend-cdcl/model` (0.5.0) maps hook events to model actions and replays the frozen runs: `replay-on-model`, `*frozen-runs*`, `frozen-run-file`, `trace-consts`, `rerun-frozen`, `trace-steps`, `steps-equal`. A frozen run's formula is `(random-3sat (make-rng seed) nvars nclauses)` from `sat-protocol/conformance`. The nine named configurations are copied into the demo.
- **logic-backend-datalog**: `logic-backend-datalog/replay` (0.5.0) has the MBT driver (`dred-driver`), the traces (`dred-trace-files`, `read-dred-traces`, `read-broken-trace`) and `replay-dred-trace` with `:strategy` and `:regime`. Section 4a still binds the backend's internal `*strategy*` to run its own script under `:reference`.

## What each section shows

1. **`:trace-hook`.** The hook is called as `(funcall hook event . args)`.
   - **1a.** PHP(3,2) as a full event stream, indented by decision level: one decision, one conflict, the learnt unit `(-2)`, a backjump to level 0, then the final level-0 conflict and `answer UNSAT`.
   - **1b.** A satisfiable random 3-SAT instance (6 variables, 22 clauses). The model is checked against every clause.
   - **1c.** PHP(5,4) with schedules that restart and reduce often: 2,828 events, including 61 restarts and 129 forgets.
   - For each run, the event counts are checked against `cdcl-backend-statistics`: decide = decisions, conflict = conflicts, learn = learnt-clauses, restart = restarts, forget = deleted-clauses. The backjump events (one per learnt clause) differ from `:backjumps`, which counts only non-chronological ones.
   - **1d.** Five instances, SAT and UNSAT, including one under `:glucose`. Each gives the same answer, model and full statistics plist with and without the hook.
   - **1e.** `:trace-hook 'print` signals a `type-error`. A `handler-bind` invokes `store-value` with a lambda, and the backend then runs with that hook.
2. **The CDCL model.** A traced run is replayed on the model's CLOS class, one event at a time. Each event must be an enabled action, and every invariant must hold after it. The model runs its own 1UIP resolution steps (`analyse`) before each learnt clause.
   - **2a.** The runs of section 1 on the model. PHP(4,3) under luby-1 takes 169 events and 225 model steps, 57 of them `analyse`.
   - **2b.** 15 random instances plus PHP(4,3) in each of the nine named configurations: 144 runs, all accepted.
   - **2c.** Two damaged event streams are refused with `spec-action-disabled`: a decision appended after the answer, and a learnt clause that is not the 1UIP clause.
   - **2d.** The six frozen runs (ITF) replay on the class through `make-clos-driver`. The solver then re-runs each formula with the run's decisions forced through `:order` / `:phase`, and takes the same steps.
   - **2e.** A frozen run with its first decision flipped diverges on `trail`. The handler invokes `continue` twice, then `abort-trace`, and the replay returns `:aborted`.
   - The model's invariants check by brute force over assignments, so keep instances small. Replaying PHP(5,4) (20 variables, 144 learnt clauses) used up SBCL's 1 GB heap. That run is in section 1c only, as counts.
3. **Session traces.** The 12 frozen traces of the session model are replayed with `replay-session-traces`.
   - **3a.** One by one on CDCL, each with its action counts and SAT / UNSAT answers.
   - **3b.** All 12 on CDCL (native sessions), DPLL (the protocol's stateless default sessions), both reference backends, and the `defspec`'s own class. All replay to the end, in a few milliseconds.
   - **3c.** A trace with its first SAT answer turned to UNSAT. On CDCL with `continue`, it diverges on `answer`, `core` and `model` at that state. On DPLL, `abort-trace` stops at the first divergence.
   - **3d.** A trace whose first `addClause` picks another clause diverges on `stack` at that state.
4. **DRed.** A small program: transitive closure over edges, then two negation strata, `unreachable(x)` (not `path(a,x)`) and `served(x)` (not `unreachable(x)`).
   - **4a.** Six steps:
     - retract `edge(a,c)`: `path(a,c)` keeps its derivation through b, so the delta is just the edge
     - retract `edge(b,c)`: 7 facts removed, `unreachable(c)` and `unreachable(d)` added
     - assert a cycle a → c → d → a
     - retract `edge(c,d)`: the cycle doesn't keep `path(a,d)` alive
     - assert and retract one fact in a single call: assert wins
     - `add-rules` with a symmetric path rule
   - After each step the model equals a fresh program's model, and the delta equals new − old. The `:reference` evaluator gives identical deltas.
   - **4b.** The 12 frozen DRed traces (240 steps) replay clean under `:reference` and under `:auto` with the shipped, always-set-at-a-time and always-per-fact thresholds.
   - **4c.** The trace of a broken model with no re-derive step diverges at state 5. The update retracts `edge(2,3)`. The broken model drops 16 facts that still have another derivation (path, even / odd, ok, quiet), and its negation then adds `cut(1)` and `cut(3)`. The backend keeps them all.
5. **Fresh `quint run --mbt` traces** (seeds fixed, so the run repeats).
   - Session model: 3 traces of 30 steps, replayed on all four backends with no divergence. One of them adds the empty clause at depth 2, which diverged on `stack` before sat-protocol 0.6.1 (#18, below).
   - CDCL model: 3 traces of 40 steps, followed by its CLOS class. These random runs are mostly `restart`, because restart is always enabled: 60 of 120 steps.
   - DRed model: 3 traces of 12 steps, clean on `:auto` and `:reference`.
6. **Writes to a map** (spec-protocol 0.3.0, [#9](https://github.com/egao1980/spec-protocol/issues/9)). Two small models write one more key per step. `put` adds the key, and is Quint's `put`; `set-key` needs the key, and is Quint's `set`. The first runs in Quint and its trace replays on the class. The second is a `spec-error` on the class and an error in Quint.

## Issues found

- **[sat-protocol#18](https://github.com/egao1980/sat-protocol/issues/18)** (fixed in 0.6.1). `session-driver` dropped an empty clause added under an open push level when it reads the stack back. The driver adds the clause as `(-selector)`, and `%observed-stack` keeps selector-only clauses only when they have another literal. A fresh session trace that adds `{}` at depth 2 (state 17) diverges on `stack` on every backend: expected `(2 {{}})`, got `(2 {})`. With `continue`, nothing but `stack` diverges, so answers, models and cores all agree. The 12 frozen traces never add an empty clause, so sat-protocol's own tests stay green. Section 5 now replays it with no divergence.
- **[sat-backend-cdcl#9](https://github.com/egao1980/sat-backend-cdcl/issues/9)** and **[logic-backend-datalog#16](https://github.com/egao1980/logic-backend-datalog/issues/16)** (done in 0.5.0 of each). Public entry points for model replay; the demo uses them.

sat-backend-cdcl 0.4.0 and logic-backend-datalog 0.4.3 showed no bug. Every traced run, frozen run and DRed step matched its model.
