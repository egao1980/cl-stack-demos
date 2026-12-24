# ui-protocol UV demo: several views per run

`harness-demos-ui-views` runs **ui-protocol 0.7.0** (slice UV) from GHCR on its `ui-protocol/headless` backend. One notice board is shown by views that differ: a full view and a compact one with a tree of its own, a view of one node, a view that is pushed its frames through a transport, and a view that may only read. Everything runs in one process, with no network and no display. Brief: cl-stack [`docs/capabilities/ui.md`](https://github.com/egao1980/cl-stack/blob/main/docs/capabilities/ui.md), "UV contract".

Every value printed comes from the run. The self-checks compare it with what the brief says, and the summary line counts the mismatches. [`demo-output.txt`](demo-output.txt) is the output of the last run (Windows, SBCL 2.6.11, the published 0.7.0), from the version line on.

## Run

```bash
cd harness/ui-views
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require :asdf)' \
  --eval '(asdf:load-system :harness-demos-ui-views)' \
  --eval '(uiop:quit (if (harness-demos-ui-views:run-demos) 0 1))' > demo-output.txt 2>&1
```

It needs SBCL and `cl-repo`. The forms use keywords, not strings, so the same line works through `cl-repo.cmd` on Windows. The exit status is 1 when a self-check fails or a section stops on an error. It has no network, model or display step, and a run takes about a second once the systems are compiled.

## What each section shows

The program is a notice board. Its full tree is a window with a title field, a "Saved N times" text, a "Pinned" / "Not pinned" text and the buttons Save, Pin and Close; Close makes the update answer `:quit`. It lists one view class of its own:

```lisp
(defmethod ui:ui-view-classes ((program board)) '(:compact))
(defmethod ui:ui-view-as ((program board) model (class (eql :compact)))
  (ui:window (list (ui:text "untitled: saved 0 times" :key "line")) :key "main" :title "Board"))
```

A frame is printed as its kind, its commit and its ops, one per line.

1. **Two view classes on one run.**
   - `ui-run-mirrors` is `(:full)` before any view and `(:full :compact)` once a `:compact` view is attached. Making the mirror is no commit: `ui-run-commit` stays 1.
   - The desk view (`:full`) shows the seven nodes, the phone view (`:compact`) the window and one line.
   - Save is clicked once. The desk's frame is `(:set 3 :string "Saved 1 time")`, the phone's is `(:set 9 :string "untitled: saved 1 time")`: different ops, both under commit 2.
   - The phone is closed and the mirrors are `(:full)` again.
2. **A subtree view.** `(make-headless-view run :root '("main" "saves"))`.
   - `ui-view-root` and `headless-view-root` answer the key path. The view's `:tree` frame is one `:create` and `(:insert 0 3 0)`: the node is the view's one root.
   - Pin is clicked: the op is outside the node, and the view's frame for commit 2 has no op. Save is clicked: the frame for commit 3 has the `:set`.
   - The view sends a click on the Save button, which is mounted but not in its tree: refused `:gone`, and `ui-explain` says `gone: node 5 is not in the tree of view 1`.
3. **Per-view echo.** Ada and Bo watch the board; Ada types the title "Minutes".
   - The default, `(ui-audience-rules)`: the model takes the value; no commit, no frame, and Bo's field still shows `""`.
   - A run made with `:audience-rules (ui-audience-rules :echo :per-view)`: one commit. Bo's frame is `(:ops ((:set 2 :value "Minutes")) 2)`, the run's own display gets the same op, and Ada, who typed it, gets `(:ops nil 2)`.
4. **A quit seen by the views.** The desk, the phone and a view of one node are attached; the desk clicks Close.
   - Each view's last frame is `:end`, with the ops that empty its own tree (a `:remove` and a `:destroy` of its root) and the run's last commit, 1: a quit has no number of its own.
   - Every link is `:detached` and `ui-views` is empty.
   - `(ui-resync run 1 :view "desk")` answers `:end` with no op, and an event sent afterwards is refused `:detached`.
5. **A transport.** `(ui-attach-view run :id "phone" :class :compact :transport (make-local-transport))`.
   - `local-transport-take` answers `(:link "phone" :connected)`, then the `:tree` frame of the compact mirror, then NIL.
   - A save pushes `(:frame "phone" :ops ((:set 9 :string "untitled: saved 1 time")) 2)`.
   - `ui-stop` pushes the `:end` frame and `(:link "phone" :detached)`.
6. **A failure path: a view that may only read.** A run made with `:view-access :read`.
   - The guest view is shown the whole tree. Its click on Save is `(:id 1 :status :refused :reason :denied)` and queues nothing.
   - `ui-explain` gives the text `denied: view guest may not click main/save`, the facts under `:because` (`(:event 1 "guest" 5 :click 1)`, `(:denied 1)`) and logic-protocol's proof of `(:refused 1 15 :denied)`.
   - The display is not a view: its click saves, and the guest gets the frame.
7. **A failure path: a view that may not attach.** A run made with `:view-access :none`.
   - `(ui-attach-view run :id "tab")` signals `ui-view-denied`. A `handler-bind` prints its restart (`use-value`: another root); a `handler-case` takes it and prints the report, `ui-error-view` (`"tab"`) and the effect of `ui-error-decision` (`:forbid`).
   - No view was attached: `ui-views` is empty and the link of `"tab"` reads `:detached`.
