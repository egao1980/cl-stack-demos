# ui-protocol UN demo: the wider vocabulary

`harness-demos-ui-vocabulary` runs **ui-protocol 0.23.0** (slice UN, and what came to drops since) from GHCR on its `ui-protocol/headless` backend, and **canvas-protocol** on its own. It shows the new nodes as an agent tree and as mount ops, one selection model for lists, state that a view owns across a re-parent and a restoration, an agent on a tree and a listbox, a refused drop, and the new canvas components as HTML. Everything runs in one process, with no network and no display. Brief: cl-stack [`docs/capabilities/ui.md`](https://github.com/egao1980/cl-stack/blob/main/docs/capabilities/ui.md), "UN contract".

Every value printed comes from the run. The self-checks compare it with what the brief says, and the summary line counts the mismatches. [`demo-output.txt`](demo-output.txt) is the output of the last run (Windows, SBCL 2.6.11, the published 0.23.0), from the version line on.

## Run

```bash
cd harness/ui-vocabulary
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require :asdf)' \
  --eval '(asdf:load-system :harness-demos-ui-vocabulary)' \
  --eval '(uiop:quit (if (harness-demos-ui-vocabulary:run-demos) 0 1))' > demo-output.txt 2>&1
```

It needs SBCL and `cl-repo`. The forms use keywords, not strings, so the same line works through `cl-repo.cmd` on Windows. The exit status is 1 when a self-check fails or a section stops on an error. It has no network, model or display step, and a run takes about a second once the systems are compiled.

## What each section shows

The programs are small: a model, an update and a view given as functions (`scripted` in [`src/demo.lisp`](src/demo.lisp)). An op is printed as the backend gets it; a tree is the text an agent reads (`ui-tree-text`).

1. **The new nodes on headless.** A desk whose view uses `heading`, `toolbar`, `link`, `progress`, `split`, `scroll`, `slider`, `switch`, `radio-group`, `status-bar`, a `popover` and a context menu.
   - The agent tree gives each node its role: `toolbar`, `link`, `progressbar`, `slider`, `switch`, `radiogroup`, `status`, and the flags `(read-only)` and `(mixed)`.
   - The mount is 42 ops. A node's props end with `:enabled :visible :a11y`, as in 0.7.0: the Plain button's `:create` is the op 0.7.0 sent.
   - The extension tail: a prop 0.8.0 adds follows `:a11y`, and only when it is not its default. The Info button's op ends `(:tooltip . "About this page") (:context-menu . "ctx")`, the Owner field's `(:read-only . t) (:description . "Set by the account")`, the menu's `(:on-open . :opened)`.
   - `(ui-act '("main" "tools" "info") :menu …)` opens the context menu for an agent: the menu's `:on-open` delivers the key path of the node it was opened on.
   - A `:change` on the slider is reported by the slider, so the only op is the progress bar's `(:set 7 :value 7)`.
2. **One selection model.** Two listboxes: Folders is `:single`, Labels is `:multiple`.
   - `(ui-facts run :selection-mode)` lists the mode of each.
   - The display selects Sent (`ui-fire … :select '("sent")`): the program receives the whole list, `(:folder ("sent"))`, and no op is owed.
   - The program selects the trash in its update: the op is `(:set 2 :selected ("trash"))` and the row reads `(selected)`.
   - `(ui-selection-rules)` is printed: two rules at rank 45.
   - A second key on the `:single` listbox is refused three ways: a view's event is `(:status :refused :reason :selection)`, with `ui-explain`'s text and facts; `ui-act` signals `ui-not-actionable` with the reason `:selection`; the display's `ui-fire` is dropped. The model keeps `("trash")`.
   - The `:multiple` listbox takes two keys, in the sender's order.
3. **Node state across a re-parent and a restoration.** A tree whose items are made with `:initial-expanded`; the tree has a run key and sits in one of two stacks.
   - `(node-owned-props …)` is `(:expanded)`, the facts are `(:owned 4 :expanded)` and `(:owned 6 :expanded)`, `ui-node-state` answers the initial `(:expanded nil)`, and the tree text marks the items `view-owned`.
   - The display expands src. The item has no `:on-toggle`: no message reaches the program, `ui-node-state` is `(:expanded t)`, and the value is in `(ui-restoration run :display)` under the item's key path.
   - The model moves the tree to the other stack. The item has a new key path and the same handle; `ui-node-state`, the `:owned` facts and the record's entry follow it.
   - The run is stopped and a new one is made with `:restoration` from the record: src is expanded by the record, docs by its `:initial-expanded`.
4. **An agent on a tree and a listbox.** A mail program: a `:multiple` listbox of files and a tree of folders whose Inbox is lazy (`:total nil`, `:on-range`). Each `ui-act` is printed with its log record and the message the program received.
   - `:toggle` then `:range '(0 20)` on the Inbox: `(:toggled t)`, `(:kids 0 20)`, and its two rows are mounted.
   - `:select` with an item's key path from the tree, `(("inbox" "mail-2"))`, then `:activate` with `("inbox" "mail-2")`.
   - `(ui-find :run run :role :listbox)` and `(ui-find :run run :name "b.txt")` find the listbox and a row; `(ui-act '("w" "files") :select :value '("b" "c") …)` selects two rows.
5. **A failure path: a refused drop.** The same program: file rows offer a payload (`:drag`), the Archive item takes drops (`:on-drop`).
   - A drop of a file on Archive is taken: the program receives `(:filed "archive" (:file "a") :on nil)`.
   - The status text is no source: `ui-act` signals `ui-not-actionable`, taken by a `handler-case`; its reason is `:not-draggable`, with `ui-error-action` and `ui-error-key-path`.
   - Archive dropped on itself is refused by the default rule with `:drop`: a condition for the agent, `(:status :refused :reason :drop)` for a view whose event names its source. `ui-explain` gives the facts, and `(ui-refusal-text :drop <facts> run)` the text `drop: w/folders/archive is not dropped on itself`.
   - The program received one message: the drop that was taken.
6. **canvas-protocol on its own.** No run and no backend: `to-html` serializes what `render` answers.
   - A `radio-group` with a description and a `field-error` (`aria-invalid`, `aria-describedby`, the message with `role="alert"`), a `checkbox` with `:checked :mixed` (`aria-checked="mixed"`), a `tree` with an open item and a selected one, a `slider` and a `progress`.
   - A slider whose `:min` is above its `:max` signals `canvas-error`, taken by a `handler-case` and printed.
7. **Where a drop comes from, and a text dropped on a window** (since 0.23.0). The program has a rule about drops: what takes drops itself is not moved.
   - A backend names what a person dragged by binding `*ui-drop-source*` around its dispatch. The note is taken, the folder is refused by the rule.
   - A drop that names no source is refused too, with the reason `:drop-source`, from the display and from a view.
   - `:on-drop-text` of the window gets a text dropped from another program. One over `+ui-dropped-text-limit+` is refused whole, and the program gets a `ui-backend-warning`.
