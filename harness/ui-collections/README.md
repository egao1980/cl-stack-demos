# ui-protocol UL demo: a long list through a window, layouts by rule, state that moves

`harness-demos-ui-collections` runs **ui-protocol 0.6.0** (slice UL) from GHCR on its `ui-protocol/headless` backend. The program is a catalogue browser: 10000 items shown through a window of 20 rows, a search field, and a layout that depends on the width a view reports. Everything runs in one process, with no network and no display. Brief: cl-stack [`docs/capabilities/ui.md`](https://github.com/egao1980/cl-stack/blob/main/docs/capabilities/ui.md), "UL contract".

Every value printed comes from the run. The self-checks compare it with what the brief says, and the summary line counts the mismatches. [`demo-output.txt`](demo-output.txt) is the output of the last run (Windows, SBCL 2.6.11, the published 0.6.0), from the version line on. The times in section 6 are as measured on that run and differ from run to run.

## Run

```bash
cd harness/ui-collections
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require :asdf)' \
  --eval '(asdf:load-system :harness-demos-ui-collections)' \
  --eval '(uiop:quit (if (harness-demos-ui-collections:run-demos) 0 1))' > demo-output.txt 2>&1
```

It needs SBCL and `cl-repo`. The forms use keywords, not strings, so the same line works through `cl-repo.cmd` on Windows. The exit status is 1 when a self-check fails or a section stops on an error. It has no network, model or display step, and a run takes about a second once the systems are compiled.

## What each section shows

The program's view is a window with a "Picked: …" text, a `choose` between a wide and a narrow layout (both hold the search field), and a `collection` of 20 buttons, "Item N", keyed `item-N`. Its `:on-range` handler is `(:scrolled)`: the update moves the window to the offset a view asks for. The breakpoint is a rule given to the run:

```lisp
:view-rules '((rule (:wide ?v) :- (:view-fact ?v :width ?w) (>= ?w 600)))
```

1. **A window of 20 on 10000 items.**
   - The first mount is 54 ops. `ui-tree-text` prints the collection as `list "Items" [main items] rows 0-19 of 10000` and each row with its index, `#0` to `#19`.
   - The fact base holds `(:total 7 10000)` and one `(:row …)` fact per materialised row: 20.
   - A view scrolls by two rows: `(ui-fire run '("main" "items") :range 2 20)` sends the program `(:scrolled 2 20)`. The commit is 9 ops: the offset, two rows removed and destroyed, two created and inserted. The 18 rows that stay keep their handles.
   - A jump to row 4700 is 81 ops, as any change of 20 rows.
   - `(ui-row '("main" "items") 4711)` is the row's key path and the total; for row 41, which is not materialised, it is `NIL` and the total.
2. **An agent and a row outside the window.** This is the failure path.
   - `(ui-act '("main" "items" "item-4711") :click)` with the window at the top signals `ui-not-actionable`. The demo prints the report, `ui-error-reason` (`:outside-window`), `ui-error-collection` (`("main" "items")`) and the restarts (`skip-action`, `use-value`).
   - The handler asks that collection for the rows with `(ui-act collection :range :value '(4700 20))`, finds the row with `ui-row`, and invokes `use-value` with the row's key path. `ui-act` returns `(:ops 1 :changed (("main" "picked")) :closed nil)` and the model has the item picked.
   - Unhandled, the caller gets the condition. A path under no collection is still `:missing`.
3. **A layout chosen by a rule.**
   - `ui-choices` before any width is reported: `:chosen :narrow`, `:depends ((:view-fact :width))`, `:because nil`.
   - Each `ui-set-view-fact` is printed with what it caused, counted around the call: calls of `ui-view`, commits and ops. A `:height` (no rule reads it) and a `:width` of 400 (the choice stays) cause none. A width of 800 causes one commit and no `ui-view` call: the run reconciles the tree it kept. 1024 causes nothing again; 500 is one commit back.
   - `ui-choices` when wide: `:chosen :wide`, `:because ((:view-fact :display :width 1024))`, the fact from logic-protocol's proof.
4. **A run key.** The search field is keyed `(run-key "search")`; the narrow layout holds it in a toolbar, the wide one in a sidebar.
   - `ui-run-key-path` is `("main" "layout" "toolbar" (:run-key "search"))`, handle 5. Someone types "lamp".
   - The layout switches. The ops have `(:remove 4 5)` and `(:insert 28 5 1)` for the field and no `:create`, `:destroy` or `:set` for it. The path is now under `"sidebar"`, the handle is still 5, and the tree text still shows `= "lamp"`.
   - `ui-changes-since` has the `:moved` entry with the new `:path` and the old one under `:from`, by `(:person "user")`: the commit belongs to the view that reported the width.
5. **Restoration records and a hand-off.** Two headless views, "phone" and "desk".
   - The phone scrolls to item 4711 and picks it, then reports what it holds with `headless-view-note`: `(:scroll-index 4711 :selected ("item-4711"))` for the list and `(:caret 4)` for the search field. The desk reports its own. Four reports make no commit and no `ui-view` call.
   - The layout switches: the caret's entry in the phone's record follows the field to its new key path.
   - The phone drops (`:away`) and is closed (`:detached`). `ui-views` lists the desk only; `(ui-restoration run "phone")` still answers.
   - The program runs the command `(hand-off "phone" "desk")`. The desk's record is the phone's entries laid over its own: the phone's list entry, the desk's tooltip, the caret. The phone keeps its record. `headless-view-restoration` is what the backend handed to the desk view. No commit.
   - `(ui-hand-off run "desk" :display)` is the same call on the run.
6. **The cost.** The same rows as a plain `stack` of all 10000 against the collection: the best first mount of 5 and the best of 20 commits that change one row's label (`ui-update`, `ui-view`, the reconcile, the headless backend). The table has the times and the op counts (54 against 20004 for the mount, 1 for each commit). On the captured run the stack cost about 100 times the window, for the mount and for a commit.
7. **What `ui-act` logs.** The `log` lines in every section are the records `ui-act` writes through log-protocol.
   - An agent reads the tree at commit 1, someone types into the search field, and the agent writes the field with `:commit 1`. `ui-stale-change` is signalled; the handler invokes `use-current`. The record is `:warn "ui-act refused"` with `:reason :stale`, and the typed value is kept.
   - A click on a row is `:info "ui-act"`.
   - A call that fails `ui-act`'s own checks (a row outside the window) writes no record.
