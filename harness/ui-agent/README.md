# ui-protocol UA demo: agent access

`harness-demos-ui-agent` runs **ui-protocol 0.17.1** (agent access, slice UA, secrets and the caret of a text field) from GHCR on its `ui-protocol/headless` backend. An agent reads the mounted tree of a running program as plain data and drives it by key path, under a policy. Nothing here uses screen coordinates or a display, and the same calls work on any backend. Brief: cl-stack [`docs/capabilities/ui.md`](https://github.com/egao1980/cl-stack/blob/main/docs/capabilities/ui.md), "Agent access".

Every value printed comes from the run. The self-checks compare it with what the brief says, and the summary line counts the mismatches. [`demo-output.txt`](demo-output.txt) is the output of the last run (Windows, SBCL 2.6.11, the published 0.17.1), from the version line on.

## Run

```bash
cd harness/ui-agent
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require :asdf)' \
  --eval '(asdf:load-system :harness-demos-ui-agent)' \
  --eval '(harness-demos-ui-agent:run-demos)' > demo-output.txt 2>&1
```

It needs SBCL and `cl-repo`. The forms use keywords, not strings, so the same line works through `cl-repo.cmd` on Windows. It has no network, model or display step, and a run takes a few seconds.

## What each section shows

1. **Runs and the agent tree.**
   - The gallery's form program runs under the name `"profile"` with `:agent-access :act`. `ui-runs` lists it with its title, backend and access level; `find-ui-run` finds it by name.
   - `ui-tree-text` prints the outline: role, accessible name, key path, value and flags per node. `ui-tree :root` returns one node as a plist (role, name, class, path, state, actions).
   - `ui-find` by role and by `(:contains …)` name; `:depth 1` leaves the form closed (`5 children not shown`).
2. **Acting.**
   - `ui-act` changes four inputs by key path, then `:submit` on the form reads the fields from the mirror.
   - Each call returns what the commit touched (`:ops`, `:changed`, `:closed`), so the agent re-reads only that subtree.
   - A `:change` whose value the view already shows is zero ops (the echo). `:focus` is a command and queues no message.
3. **Native modals are nodes.** In the windows program the agent opens a dialog from the menu and closes it, answers the file chooser with `:choose`, and dismisses the alert with `:dismiss "No"`, all by key path.
4. **A failure path.**
   - Clicking the disabled "-" signals `ui-not-actionable` with reason `:disabled`. The other reasons are shown too: `:missing`, and `:no-handler` for a node without that handler and for an unknown action.
   - A handler invokes `use-value` with another key path, and the click lands on "+". `skip-action` makes `ui-act` return NIL.
5. **Access.**
   - The default is `:read`: the tree can be read, `ui-act` is refused with reason `:denied`, and `policy-explain` on the condition's decision says why. `:none` refuses reading too.
   - A policy-protocol policy permits reading, asks before "+" and forbids "-". With nobody to answer, the action is refused. A handler on `ui-action-needs-approval` (a condition that is not an error) picks `approve` or `deny`.
   - Every action is logged through log-protocol with the run, key path, action and caller (`*ui-agent*`); refusals are warnings. The demo prints each record.
6. **Waiting and watching.**
   - `ui-wait-for` on the clock program blocks until the ticks text reads "3". The headless clock is virtual, so the wait moves it to 3 and the `every` subscription fires meanwhile.
   - A wait for something that never appears signals `ui-wait-timeout` after exactly its 2.5 virtual seconds.
   - `ui-watch` received each commit's plist on a thread that is not the UI thread; `ui-unwatch` returns T, then NIL.
7. **Secrets.**
   - A screen shows a recovery key in a badge, a code block, a table and a button's label, each marked `:a11y (:secret t)`. The tree, its text and `ui-node-props` have `:redacted` in their place; the badge with a `:label` of its own is called by it.
   - `ui-find` for a part of the key answers as it does for a wrong guess. The button still works by its path.
   - A public badge that takes the key and the mark in one step is hidden from its first commit on.
   - An alert marked secret tells its button labels (since 0.15.0), so the agent can choose one; its title and message stay hidden. A label is public: the key does not belong in one.
8. **The caret of a text field** (since 0.17.0).
   - The person selects a word in a note; the agent reads `:caret` and `:selection` and takes the word out of `:value`. It writes in place of the word with `:insert-text`, places the caret with `:select-text` and writes there.
   - The person types between the agent's read and its insert, and no letter is lost. An agent that names what it read (`:saw`) is told with `ui-stale-change` and invokes `use-current`.
   - A place outside the text is refused with `:outside-text`. A passphrase field has no caret and takes no selection; an insert goes in and tells nothing.
   - No display backend reports a caret yet, so this is headless: the backend is made with `:capabilities '(:text-selection t)`, and `ui-fire` is the person. The last lines show a backend without it: no caret, and the actions are refused.
