# ui-spec UM demo: the checked model of a UI run, replayed on the real code

`harness-demos-ui-model` runs **ui-spec 0.1.0** (slice UM) from GHCR against **ui-protocol 0.4.0**. ui-spec is one `defspec`: a model of the ui-protocol run, its views, their links and their outbox. The demo emits it as Quint, lets quint check it, uses it as a CLOS protocol, and replays its frozen traces on a headless ui-protocol run. Brief: cl-stack [`docs/capabilities/ui.md`](https://github.com/egao1980/cl-stack/blob/main/docs/capabilities/ui.md), "UM contract".

Every value printed comes from the model, from quint or from the run. The self-checks compare it with what the brief says, and the summary line counts the mismatches. [`demo-output.txt`](demo-output.txt) is the output of the last run (Windows, SBCL 2.6.11, quint 0.32.0, the published 0.1.0), from the version line on.

## Run

```bash
cd harness/ui-model
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require :asdf)' \
  --eval '(asdf:load-system :harness-demos-ui-model)' \
  --eval '(uiop:quit (if (harness-demos-ui-model:run-demos) 0 1))' > demo-output.txt 2>&1
```

It needs SBCL and `cl-repo`. The forms use keywords, not strings, so the same line works through `cl-repo.cmd` on Windows. Section 2 needs [quint](https://github.com/informalsystems/quint) (`npm install -g @informal/quint`, found through `QUINT_BIN` or `PATH`); without it the section says so and the rest runs. It has no network, model or display step. A run takes about three minutes, most of it the first compile and quint.

## What each section shows

1. **One defspec, two projections.** `(spec-protocol:emit 'ui-spec:ui-run-model)` is the Quint module `UiRun`, the same text as the golden file ui-spec ships. The module's actions and the seven invariants are listed.
2. **Quint checks the model.**
   - Typecheck, and the nine examples of the UD contract as Quint runs.
   - Random simulation, 1000 runs of 30 steps with all seven invariants, on the contract step and on the step where a given-up id tries to attach again.
   - The deliberately broken variant, ui-protocol 0.4.0 as built: quint finds a run that breaks `at-most-once`, and the demo prints its last steps and the ids the handler saw.
   - With a JDK that spec-backend-quint finds, a bounded check with Apalache. Not on Windows yet ([spec-backend-quint#8](https://github.com/egao1980/spec-backend-quint/issues/8)).
3. **The same model as a CLOS protocol.**
   - A view goes away, fires an event (`:queued`), the handler changes, the view returns: an `:ops-frame` and `:refused-stale`.
   - An event resent is applied once.
   - An action whose guard is false signals `spec-action-disabled`.
   - **The failure path:** the as-built action `reattach-fresh` and a resend signal `spec-invariant-violation` three times. The handler prints each invariant and its restarts and invokes `continue`; the event has then gone through dispatch twice.
4. **Frozen traces replayed on a headless ui-protocol run.** Three scenario traces are printed step by step (a stale event, a whole-tree frame after too long away, a request cancelled when the last view goes) and replayed with `ui-spec.headless:headless-driver`: every state of the model is compared with the run after each action. The other ten contract traces conform too.
5. **A trace ui-protocol does not follow.**
   - `link-reattach-0`: the contract says a given-up id is never used again. ui-protocol 0.4.0 attaches it, so the replay signals `spec-conformance-divergence` at `reattachView` on `link`. The handler prints the step, both values and the restarts, and invokes `abort-trace`; `replay-trace` returns `:aborted`.
   - The counterexample of section 2, replayed on the same code, conforms: ui-protocol 0.4.0 really handles one event twice ([ui-protocol#25](https://github.com/egao1980/ui-protocol/issues/25)).
   - When ui-protocol refuses the id, this section prints the other outcome and stays green.
6. **The driver notices a run that is not the model's.** The same trace on a run made with `:commit-history 0` diverges on `applied`: the model is not replayed loosely.
