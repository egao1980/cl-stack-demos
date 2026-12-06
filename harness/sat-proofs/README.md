# SAT proofs demo: DRAT logging, checking, and backends that cannot log

`harness-demos-sat-proofs` is a tour of **sat-protocol 0.4.0** proof logging ([egao1980/sat-protocol#11](https://github.com/egao1980/sat-protocol/issues/11), PR #14), from GHCR. Covered here:

- the `:proof` argument of `solve`, `minimize`, `unsat-core` and `make-sat-session`
- `make-proof-collector` and its records
- `write-drat` / `read-drat`, `make-drat-sink` and `write-dimacs` / `read-dimacs`
- the certificate checkers `check-unsat-proof`, `check-model` and `check-proof-record` from `sat-protocol/conformance`
- `sat-proof-unsupported` and its `continue` restart

The published backends don't log proofs yet. **sat-backend-cdcl 0.2.0** and **sat-backend-dpll 0.1.0** have no `:proof` in `backend-features`, and section 8 shows what a `:proof` argument does on them. Every logged proof here comes from the conformance suite's `reference-backend` with `:propagate t :proof t`. That is a naive search with unit propagation, and it writes one DRAT lemma per refuted decision path. Section 9 checks a proof that **Glucose 3** wrote (through python-sat) with the same Lisp checker.

Every proof and model is checked, and the summary line counts the mismatches (151 checks, 0 mismatched in the last run). Everything is in [`src/demo.lisp`](src/demo.lisp). [`demo-output.txt`](demo-output.txt) is the output of the last run, on macOS arm64 with SBCL 2.6.11.

## Run

```bash
cd harness/sat-proofs
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-sat-proofs")' \
  --eval '(harness-demos-sat-proofs:run-demos)' > demo-output.txt 2>&1
```

It needs SBCL and `cl-repo` and takes about two seconds. There's no network step. `run-demos` binds `sat:*sat-backend*` to NIL, and every call names its backend. It returns `NIL` if a check fails or a section stops on an error. Temporary files go to a fresh directory under the system temp dir, deleted at the end.

The python-sat side is run separately, and its outputs are committed:

```bash
cd harness/sat-proofs
uv run --with python-sat python python/cross_check.py
```

[`python/cross_check.py`](python/cross_check.py) reads [`data/php-5-4.cnf`](data/php-5-4.cnf) and [`data/assume.cnf`](data/assume.cnf), solves them with Glucose 3 and MiniSat 2.2, and writes [`python/glucose-php-5-4.drat`](python/glucose-php-5-4.drat) and [`python/pysat-output.txt`](python/pysat-output.txt). Section 2 checks that `data/php-5-4.cnf` is byte-identical to what `write-dimacs` writes for PHP(5,4).

## What each section shows

1. **Pigeonhole.** PHP(n+1,n) for n = 2 to 5 goes through `(solve cnf :backend ref :proof collector)`. All four are UNSAT, with one record each and 3, 17, 103 and 749 lemmas. `check-unsat-proof` accepts every one, in at most 10 ms. The PHP(5,4) record prints its first and last DRAT lines, ending with the empty clause `0`. It also passes `check-proof-record`, and passes again after a `write-drat` / `read-drat` round trip.
2. **Files and stream sinks.**
   - `write-dimacs` and `write-drat` write PHP(5,4) and its proof to files. `read-dimacs` and `read-drat` read back the same clauses and lines.
   - `check-unsat-proof` takes the two pathnames directly and accepts them.
   - `:proof` given a string stream gets a DRAT sink: `c search 1`, the lemmas, `c status unsat`. The checker accepts that text with its comment lines.
   - `make-drat-sink` on `unsat-core :minimal nil` adds a `c assumptions 1 -3` line.
3. **Damaged proofs are refused, with the failing line.**
   - **a.** Removing any one of the 103 lemmas is never caught. The checker is right about that: the proof is very redundant, and unit propagation re-derives every later lemma without the lost one. Removing the 35 lemmas of the x1-true subtree is refused at line 68, the empty clause, `:not-implied`. The empty clause alone, `0`, is refused at line 1.
   - **b.** An extra first lemma `1 0` (pigeon 1 in hole 1) fails at line 1, `:not-implied`.
   - **c.** The first 51 lines alone fail at line 52, `:no-conflict`.
   - **d.** An inserted `(:add 3 0 2)` fails at line 11, `:malformed`.
   - **e.** The intact proof against PHP(5,4) without pigeon 5's clause (which is SAT) fails at line 18.
   - **f.** DRAT text with `x7` for a literal makes `read-drat` signal `sat-dimacs-error` (line 3, "token is not an integer"). A `handler-bind` invokes `skip-line`, so 102 of the 103 lines are read. The rest still checks, as in a.
4. **Assumptions.** The CNF `(-1 2) (-2 3) (4 5)` is UNSAT under `x1, -x3`. The record keeps the assumptions `(1 -3)`, and its single lemma `3 -1 0` is the clause over the negated assumptions. `check-unsat-proof` accepts it with `:assumptions (1 -3)`. Without them it answers `NIL, line 2, :no-conflict`, because the CNF alone is SAT. `proof-record-problem` (the CNF plus the units `1` and `-3`) with the proof and `0` is accepted with no assumptions. On the SAT side, `check-model` accepts the model under `(1)`. It rejects a flipped literal (returns the false clause `(-2 3)`), a missing assumption `-4`, and a clash `-1`.
5. **`minimize :proof`.** A minimum-weight vertex cover (7 vertices, 9 edges) is run under `:linear-bdd`, `:linear-totalizer`, `:stratified` and `:core-guided`. Every strategy gives cost 7, which matches brute force over all 128 subsets, with `optimal-p` T. Each search is one record, and every record checks:
   - `:linear-bdd` has 6 SAT records and a final UNSAT one.
   - `:linear-totalizer` has 2 records, the second over 92 clauses with the bound.
   - `:core-guided` has 47 records under changing assumptions.
6. **`unsat-core :proof`.** Six pins hold two conflicts, {1, -3} and {4, -5}.
   - `:minimal nil` makes one final-conflict search, which returns all six.
   - Deletion makes 7 searches (5 UNSAT, 2 SAT) and returns `(4 (:not 5))`. The core alone is UNSAT, with a checked proof.
7. **Sessions with `:proof`.** One script runs on two kinds of session: PHP(3,2) behind selector 7, `session-solve` with and without the selector, `session-unsat-core` → `(7)`, two more clauses, then `session-minimize` (cost 5).
   - A stateless session (`reference-backend` has no native session) gives ordinary records.
   - A stateful session (`reference-session-backend :proof t`) gives cumulative records: each carries every clause given to the backend so far and every line logged so far. So the third record has 3 lemmas although its own search added none.

   All 10 records check.
8. **Backends that cannot log.** For `cdcl-backend`, `dpll-backend` and a `reference-backend` without `:proof t`, `backend-features` is NIL.
   - With no handler, `(solve php :proof c)` signals `sat-proof-unsupported`, whose report names the backend.
   - With a `handler-bind` that calls `continue`, the search runs without a proof. PHP(5,4) comes back UNSAT, the collector stays empty, and there is no certificate.
   - On CDCL, `minimize`, `unsat-core` and `make-sat-session` signal once each and continue. The session opens without a proof.
   - `:proof 42` signals a `type-error` whose expected type is `(or null proof-sink stream)`.
9. **python-sat cross-check.**
   - Glucose 3 refutes `data/php-5-4.cnf` (30 conflicts) and writes a 39-line DRAT proof with 9 deletions. The Lisp `check-unsat-proof` accepts it. It accepts it without its final `0` too, and refuses its first half (`:no-conflict`).
   - MiniSat's core under `[1, -3]` on `data/assume.cnf` is `[1, -3]`, the same as the Lisp `unsat-core`.
   - MiniSat's model `[1, 2, 3, 4, -5]` under `[1]` passes `check-model`.
   - CDCL also says UNSAT on PHP(5,4), but without a proof.

## Findings

- No bug in sat-protocol 0.4.0 showed up: every record of every front end checked, and every damaged proof that should fail failed at a sensible line.
- The gap is that no published backend logs. Proof logging works end to end only on the conformance `reference-backend`, which is fine for small instances only. sat-backend-cdcl and sat-backend-dpll still need the `:proof` feature (DRAT lemmas from conflict analysis, deletions from clause-database reduction) before a real solver can hand out a checkable UNSAT certificate. Both are tracked already: [egao1980/sat-backend-cdcl#5](https://github.com/egao1980/sat-backend-cdcl/issues/5) and [egao1980/sat-backend-dpll#2](https://github.com/egao1980/sat-backend-dpll/issues/2). This demo filed no new issue.
- A tree-search RUP proof is very redundant (finding 3a): dropping any single lemma goes unnoticed. That's correct DRAT semantics. It means a damage test needs to remove more than one line.
