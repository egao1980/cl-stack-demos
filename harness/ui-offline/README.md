# ui-protocol UD demo: a view goes away and comes back

`harness-demos-ui-offline` runs **ui-protocol 0.4.0** (slice UD) from GHCR on its `ui-protocol/headless` backend. A run is shown by a view whose link drops and returns: the view's events wait in an outbox, the run goes on, and on return the view resyncs by commit number and delivers the outbox by event id. Everything runs in one process on the backend's virtual clock, with no network and no display; a webview tab or a remote window is a view of the same kind. Brief: cl-stack [`docs/capabilities/ui.md`](https://github.com/egao1980/cl-stack/blob/main/docs/capabilities/ui.md), "UD contract".

Every value printed comes from the run. The self-checks compare it with what the brief says, and the summary line counts the mismatches. [`demo-output.txt`](demo-output.txt) is the output of the last run (Windows, SBCL 2.6.11, the published 0.4.0), from the version line on.

## Run

```bash
cd harness/ui-offline
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require :asdf)' \
  --eval '(asdf:load-system :harness-demos-ui-offline)' \
  --eval '(harness-demos-ui-offline:run-demos)' > demo-output.txt 2>&1
```

It needs SBCL and `cl-repo`. The forms use keywords, not strings, so the same line works through `cl-repo.cmd` on Windows. It has no network, model or display step, and a run takes a few seconds.

## What each section shows

The program is a small desk: a counter, an Archive / Restore button, a "Publish draft" button that exists only while the desk is not archived, a "Delete draft" button and, when asked, a "Save changes?" alert. It subscribes to `(view-event :link)`.

1. **A view attaches.**
   - `ui-run-commit` is 1 after the first mount. A run with no view is a 0.3.0 run.
   - `make-headless-view` attaches a view of class `:compact`; `ui-views` lists `(:id 1 :class :compact :link :connected)`, and the program gets `(:link :attach 1 :compact)` as an ordinary message.
   - The view is sent the whole tree at commit 1, then each commit as ops. A click in the view is an event with an id; its result is `(:id 1 :status :applied)`.
   - `ui-tree` returns the commit number as its second value.
2. **Away and back.**
   - `ui-offline-rule` answers what a view does with an event while away: `:queue` for a click, `:drop` for a focus report, `:block` for the click the run's `:offline-rules` name.
   - The link drops. Four clicks are queued with ids 1 to 4, each made against commit 1; the focus report is dropped and the blocked click is refused at once.
   - Meanwhile someone at the run's own display archives the desk: "Publish draft" is removed and the mode button's handler changes.
   - The view returns: it gets the ops it missed, then sends its outbox in order. Each event gets a result: the two "+" clicks are applied, the click on the removed button is refused as `:gone`, and the Archive click, whose handler changed since the view's commit, as `:stale`. Nothing is dropped silently.
   - A resend of ids 1 and 2 returns the remembered results and queues nothing: at most once.
3. **Resync by commit.** With `:commit-history 2`, `ui-resync` returns `:ops` with the ops since a commit the run still keeps, `:ops` with none for a current view, and `:tree` with the ops that build the whole tree for a commit that is too old. A view away for longer than the history gets a `:tree` frame and ends on the current commit.
4. **Given up after the away period.** The run has `:away-timeout 30` and an alert open. After 29 virtual seconds away the view is still `:away` and the alert still pending. After 31 the view is `:detached`: the program gets `(:link :detach "tab-7" :compact)` and then the alert's cancel form `(:answer :cancelled :detached)`, so the model stops waiting. An event the detached view still sends is refused with `:detached`. The run outlives its views.
5. **A failure path.** `ui-view-away` with a mistyped view id signals `ui-unknown-view`; the handler prints the condition and its restarts and invokes `use-value` with the right id, and that view goes away. Unhandled, the caller gets the error.
6. **Rules are data.** `(ui-event-rules)` prints the default event rules: logic-protocol rules that conclude `(:refused id rank reason)`, lowest rank first. A run started with one more rule at rank 5 refuses every click as `:frozen`.
