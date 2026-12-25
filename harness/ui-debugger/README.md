# ui-protocol UT demo: a debugger of a running UI

`harness-demos-ui-debugger` runs **ui-protocol 0.9.0** (slice UT) from GHCR on its `ui-protocol/headless` backend. A stock list is inspected through `ui-protocol/debugger`: an agent reads it in a tool window, asks why a fact holds, and answers an error in the program's update with one of its restarts. The demo also shows an attach and a restart that are refused. Everything runs in one process, with no network and no display. Brief: cl-stack [`docs/capabilities/ui.md`](https://github.com/egao1980/cl-stack/blob/main/docs/capabilities/ui.md), "UT contract".

Every value printed comes from the run. The self-checks compare it with what the brief says, and the summary line counts the mismatches. [`demo-output.txt`](demo-output.txt) is the output of the last run (Windows, SBCL 2.6.11, the published 0.9.0), from the version line on.

## Run

```bash
cd harness/ui-debugger
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require :asdf)' \
  --eval '(asdf:load-system :harness-demos-ui-debugger)' \
  --eval '(uiop:quit (if (harness-demos-ui-debugger:run-demos) 0 1))' > demo-output.txt 2>&1
```

It needs SBCL and `cl-repo`. The forms use keywords, not strings, so the same line works through `cl-repo.cmd` on Windows. The exit status is 1 when a self-check fails or a section stops on an error. The demo itself has no network, model or display step.

## What each section shows

The program is a stock list: a "N boxes" text, a place, and the buttons Add and Import. Import signals an error in `ui-update` while the delivery is broken. The place is said in full on a wide display only, by a rule of the run:

```lisp
(logic:rule (:wide ?v) :- (:view-fact ?v :width ?w) (>= ?w 600))
```

The tool window is a second headless run, named `"tool"`, of the program `(make-debugger inspection)`. A line that starts with `claude:` is an agent's `ui-act` on it.

1. **An inspection changes nothing in its target.** `(ui-inspect run)`, then a tool window on it.
   - Every panel is opened and Refresh is clicked. The target's commit, model, views and facts are the same as before, and `(ui-ops run)` is empty.
   - The window is closed and the target goes on.
2. **An agent reads the tool window.**
   - The tree panel has one row per node of the target, keyed by the node's handle. A click on the row of Add shows the node's path, handle, role, name, class and actions, and the facts that name its handle.
   - The facts panel is narrowed to the relation `handler`.
   - `(ui-inspection-snapshot inspection)` is one plist; its 18 keys are printed, and the handle of each node.
3. **Why a fact holds.** The display reports a width of 800.
   - `(ui-why run '(:wide :display))` answers the base fact `(:view-fact :display :width 800)`. A given fact is its own base fact. A fact that does not hold gives NIL and NIL, and with `:assume` the answer is the assumed fact.
   - In the window: the query `(:wide ?v)`, a click on its answer, and the same base fact under `why`.
4. **An error in the update, and a restart chosen in the window.** Import is clicked inside `with-ui-debugger`.
   - The status says `stopped`, and the card shows the condition's report with a button per restart. The run's own three are printed (`retry-message`, `skip-message`, `abort-run`). The restarts of the process around the run follow them on the card; they differ with the caller, so they are only counted.
   - The agent clicks `skip-message`: the target keeps its model, and Add still works.
   - Import is clicked again. The delivery is mended while the run waits in the stop, the agent clicks `retry-message`, and the ten boxes arrive.
   - `ui-inspection-stops` and the stops panel keep both outcomes.
5. **What the run remembers.**
   - `(ui-view-results run "desk")`: Ada's click `:applied`, and a click on a node that is not there refused `:gone`.
   - `(ui-act-log :run run)`: an agent's click performed at commit 3, and one refused `:denied` by the run's policy.
   - The views panel and the log panel show the same records as tables.
6. **A failure path: an attach that is refused.** The target's `:agent-access` policy forbids `"read"`. `ui-inspect` signals `ui-not-actionable` with the action `:read`, the reason `:denied` and the decision; the target runs on.
7. **A failure path: a restart that is refused.** The target is made with `:agent-access :read`.
   - The agent clicks `skip-message`. The card shows `denied: …` and the stop stays pending. `ui-choose-restart` with `:agent "claude"` is refused in the same way.
   - The agent clicks Decline. The condition is not swallowed: the caller gets the `ui-update-error`.
   - A late `ui-choose-restart` on the stop signals `ui-stale-stop`, which says it was declined.
8. **The gallery tools.** `(gallery-names :tools t)` is `(:debugger :restarts)`. Each is run by its agent script, against a target on a thread of its own: `:debugger` on the gallery's todo list, `:restarts` on a run whose update signals on `:boom`.

## Reading a tool window as an agent

`ui-tree-text` prints a node's role, name, path and value. The pairs of a `kv-list` (the selected node) and the rows of a `table` (stops, results, acts) are not in that outline: read them from the node `ui-tree` returns, under `:pairs` and `:rows`, as the demo does.
