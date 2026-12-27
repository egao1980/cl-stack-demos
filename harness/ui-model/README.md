# ui-spec UM demo: the checked models of a UI run, its views, the wire and drops, replayed on the real code

`harness-demos-ui-model` runs **ui-spec 0.3.0** (slice UM) from GHCR against ui-protocol 0.23.0 and ui-wire 0.11.0, or later. ui-spec is four `defspec`s: the ui-protocol run with its views, their links and their outbox; several views on one run; the wire between a run and a view; and drops. The demo emits the first as Quint, lets quint check it, uses it as a CLOS protocol, and replays its frozen traces on a headless ui-protocol run. Brief: cl-stack [`docs/capabilities/ui.md`](https://github.com/egao1980/cl-stack/blob/main/docs/capabilities/ui.md), "UM contract".

Every value printed comes from the model, from quint or from the run. The self-checks compare it with what the brief says, and the summary line counts the mismatches. [`demo-output.txt`](demo-output.txt) is the output of the last run (Windows, SBCL 2.6.11, quint 0.35.1, the published 0.3.0; the versions of the rest are in its first line), from the version line on.

## Run

```bash
cd harness/ui-model
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require :asdf)' \
  --eval '(asdf:load-system :harness-demos-ui-model)' \
  --eval '(uiop:quit (if (harness-demos-ui-model:run-demos) 0 1))' > demo-output.txt 2>&1
```

It needs SBCL and `cl-repo`. The forms use keywords, not strings, so the same line works through `cl-repo.cmd` on Windows; without an `sbcl` on `PATH`, write `ros +Q run --` for `sbcl`. Section 2 needs [quint](https://github.com/informalsystems/quint) (`npm install -g @informal/quint`, found through `QUINT_BIN` or `PATH`); without it the section says so and the rest runs. It has no network, model or display step. A run takes about three minutes, most of it the first compile and quint.

## What each section shows

1. **One defspec, two projections.** `(spec-protocol:emit 'ui-spec:ui-run-model)` is the Quint module `UiRun`, the same text as the golden file ui-spec ships. The module's actions and the seven invariants are listed.
2. **Quint checks the model.**
   - Typecheck, and the nine examples of the UD contract as Quint runs.
   - Random simulation, 1000 runs of 30 steps with all seven invariants, on the contract step and on the step where a given-up id tries to attach again.
   - The deliberately broken variant, ui-protocol 0.4.0 as built: quint finds a run that breaks `at-most-once`, and the demo prints its last steps and the ids the handler saw.
   - Where quint can run Apalache (`verify-available-p`: a JDK, and not Windows), a bounded check.
3. **The same model as a CLOS protocol.**
   - A view goes away, fires an event (`:queued`), the handler changes, the view returns: an `:ops-frame` and `:refused-stale`.
   - An event resent is applied once.
   - An action whose guard is false signals `spec-action-disabled`.
   - **The failure path:** the as-built action `reattach-fresh` and a resend signal `spec-invariant-violation` three times. The handler prints each invariant and its restarts and invokes `continue`; the event has then gone through dispatch twice.
4. **Frozen traces replayed on a headless ui-protocol run.** Three scenario traces are printed step by step (a stale event, a whole-tree frame after too long away, a request cancelled when the last view goes) and replayed with `ui-spec.headless:headless-driver`: every state of the model is compared with the run after each action. The other ten contract traces conform too.
5. **A trace ui-protocol 0.4.0 does not follow.** A later one refuses the id ([ui-protocol#25](https://github.com/egao1980/ui-protocol/issues/25)): the trace then conforms and the broken variant diverges, as in `demo-output.txt`. On 0.4.0:
   - `link-reattach-0`: the contract says a given-up id is never used again. ui-protocol 0.4.0 attaches it, so the replay signals `spec-conformance-divergence` at `reattachView` on `link`. The handler prints the step, both values and the restarts, and invokes `abort-trace`; `replay-trace` returns `:aborted`.
   - The counterexample of section 2, replayed on the same code, conforms: ui-protocol 0.4.0 really handles one event twice.
6. **The driver notices a run that is not the model's.** The same trace on a run made with `:commit-history 0` diverges on `applied`: the model is not replayed loosely.
7. **Several views on one run.** A trace of `ui-views-model` where a view of a mirror reports a value: `make-views-driver` conforms. **Seeded fault:** the same trace on a run with the default audience rules, which take that value for a commit, is caught at `commit`.
8. **The wire, message by message.** Traces of `ui-wire-model` on a channel that can hold back and lose messages.
   - An event sent twice under its id: answered twice, applied once.
   - **Seeded fault:** a program that does not mark its secret field as one is caught at `leaked`, as soon as the value is in a message.
   - A view lost its first frame and is back with no commit ([ui-wire#29](https://github.com/egao1980/ui-wire/issues/29)): it gets the tree, as the contract says. The rule of ui-wire before 0.11.0, ops from the lost frame, is a fault of the model now, and its trace diverges.
9. **Drops: who may drop what where.** `ui-drops-model`: a drop names its source, and is judged when it lands.
   - A table of 17 scenarios with the answer of each, replayed on ui-protocol and through ui-wire: a drop that waited while its source was remounted or removed, while the bin went out of sight or where the view may not drop, a drop that names no source with and without a rule about drops, an agent, the display. One cannot be said on a wire: a view names a card it was never sent.
   - **Seeded fault:** a run whose program lost its rule drops a card that is switched off, and is caught at `lastResults`.
   - **The failure path:** the trace of a model where a drop follows its source to the node in its place signals `spec-conformance-divergence`; the handler invokes `abort-trace`.
