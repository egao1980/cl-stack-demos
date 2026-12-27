# ui-protocol UR demo: who changed what, stale changes and why

`harness-demos-ui-rebase` runs **ui-protocol 0.18.0** from GHCR on its `ui-protocol/headless` backend. Two people, Ada and Bo, and an agent work on one run: the run keeps a fact base, says who last changed each value, refuses a change made against a value that someone else changed meanwhile, and explains every refusal. Everything runs in one process, with no network and no display. Brief: cl-stack [`docs/capabilities/ui.md`](https://github.com/egao1980/cl-stack/blob/main/docs/capabilities/ui.md), "UR contract".

Every value printed comes from the run. The self-checks compare it with what the brief says, and the summary line counts the mismatches. [`demo-output.txt`](demo-output.txt) is the output of the last run (macOS arm64, SBCL 2.6.11, the published 0.18.0), from the version line on.

## Run

```bash
cd harness/ui-rebase
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require :asdf)' \
  --eval '(asdf:load-system :harness-demos-ui-rebase)' \
  --eval '(uiop:quit (if (harness-demos-ui-rebase:run-demos) 0 1))' > demo-output.txt 2>&1
```

It needs SBCL and `cl-repo`. The forms use keywords, not strings, so the same line works through `cl-repo.cmd` on Windows. The exit status is 1 when a self-check fails or a section stops on an error. It has no network, model or display step, and a run takes a few seconds once the systems are compiled.

## What each section shows

The program is a shared shelf form: a "Stock: N" text, a name field anyone may overwrite, and a "take" field. Its update refuses a take that is larger than the stock with `(ui-refuse :invalid)`, and it keeps `*ui-event-principal*` of each message in its model.

1. **The fact base.**
   - A run keeps one logic-protocol program for its life. `(ui-facts run :commit)` is `((:commit 1))` after the first mount; `(ui-facts run :mounted)` has one fact per node, by handle.
   - `(ui-query run '(:handler ?h :change))` answers which nodes take a `:change`: the two fields.
   - The program restocks. The base follows the commit's ops: `(:commit 2)` and `(:changed 2 :string 2 "program")`, the last change of the stock text.
   - `:assume` adds facts for one read: an assumed event on a node that is not mounted is `(:refused 1 10 :gone)`, and the base is as it was afterwards.
2. **Who changed what.**
   - `ui-view-principal` is `(:person "Ada")` for Ada's view and `(:person "view-3")` for a view attached without a principal.
   - A value a view reports (an echo) makes no commit: it is a change numbered as the commit being made, `(:changed 3 :value 2 "Ada")` while the run is still at commit 1.
   - Bo takes 2, someone at the run's own display takes 1, the program restocks and the agent "scribe" renames the shelf. `(:changed …)` holds the last change of each prop and its author: `"program"`, `"scribe"`, `"user"`.
   - The update saw each sender in `*ui-event-principal*`: `(:person "Ada")`, `(:person "Bo")`, `(:person "user")`, `(:program "program")`, `(:agent "scribe")`. Outside `ui-update` it is NIL.
3. **A queued change that went stale, and why.**
   - Bo's link drops and so does Ada's phone; each queues a name. Ada, connected on her laptop, names the shelf.
   - Bo returns. His outbox is sent as queued, a queued event is `:if-unchanged`, and the result is `(:id 1 :status :refused :reason :stale)`.
   - `ui-explain` returns that result with `:text` (`stale: "Ada" changed :value of main/name since commit 1, which the event was made against`), `:because` (the facts the refusal rests on: the author, Ada's change, the event, that it was queued, its target prop), `:current` (the value now) and logic-protocol's proof as a second value.
   - Ada's phone returns with a change made against the same commit and is applied: a sender's own changes never make its events stale.
   - Bo, connected again, is `:last-wins`.
4. **`:saw` decides exactly.** The headless view sends no `:saw`, so two plain views send events with `ui-deliver`.
   - Ada's queued event against commit 1 is stale by commit numbers. The same change with `:saw "Bo"` is applied: she did see Bo's value.
   - An event of Bo's against the current commit is not stale by commit numbers. `ui-query` with the event's facts assumed says so without sending anything, and says `(:refused 9 25 :stale)` once `(:saw-differs 9)` is assumed.
   - Sent with the value Bo saw, which Ada has replaced, it is refused: `stale: :value of main/name is no longer the value the sender saw`. Sent with the current value it is applied.
5. **A `:rebase` stale rule.** The run is made with `:stale-rules '((:rebase :key-path ("main" "take")))`.
   - Bo goes away and queues two takes, 4 and then 2, of a stock of 5. Ada takes 3: the update is first tried on a scratch model (`*ui-speculating*`), which leaves the model alone, then run for real in the batch.
   - Bo returns: `((:id 1 :status :refused :reason :invalid) (:id 2 :status :applied))`. The take of 4 was refused by the update through `ui-refuse`; the take of 2 was tried against the model the first one leaves.
   - `ui-explain` gives `invalid: the update refused the message` with `:because ((:rejected 1 :invalid))`, and `applied` for the other.
6. **What changed since an agent read.** An agent reads the tree at commit 1 (the second value of `ui-tree`). `ui-changes-since 1` then returns Ada's reported name at once, under the number of the commit being made, and after Bo's take the two echoes followed by the `:set` of the stock text, each with `:by` and `:views`, the current commit and `complete-p`.
7. **A failure path.** The agent "scribe" writes the name with `ui-act … :commit 1` after Ada changed it.
   - `ui-stale-change` is signalled; the demo prints the condition and its readers `ui-stale-change-text`, `ui-stale-change-current` and `ui-stale-change-commit`.
   - A handler prints the restarts (`use-current`, `rebase`, `force`, `skip-action`, `use-value`) and invokes `use-current`: `ui-act` returns `(:ops 0 :changed nil :closed nil)` and the name is kept.
   - `rebase` on the name: the update accepts and the action is performed; the last change is the agent's.
   - `rebase` on the take field with 4 of the 2 left: the update refuses and the caller gets `ui-not-actionable` with reason `:invalid`.
   - `force` under the access level `:act` performs the action as `:last-wins`. On a run whose policy permits only `"read"` and `"change"` it is `ui-not-actionable` with reason `:denied`.
   - The `log` lines are the records `ui-act` writes through log-protocol, with the caller. As published, an action that ends in a refusal after the stale check is still logged as `:info "ui-act"`.
8. **A given-up view id.** A view attached as `"tab-7"` is detached. Attaching `"tab-7"` again signals `ui-unknown-view`; the handler prints the condition and invokes `use-value` with `"tab-8"`, which is attached with its principal. Unhandled, the caller gets the error.
9. **A read-only field** (0.18.0). The program locks a note that Ada and Bo have open, then writes to it.
   - Both views show the program's text.
   - Bo's `:change`, made at the commit he sees, is refused, `:read-only`. `ui-explain` gives the text and `:current`, which his view puts back.
   - The same from the run's own display is dropped.
   - A letter typed at the commit before the lock is kept.
   - `(ui-facts run :read-only)` is the standing fact the rule reads.
