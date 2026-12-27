# ui-protocol demo: row keys, and a run that outlives its thread

`harness-demos-ui-row-keys` runs **ui-protocol 0.21.0** from GHCR. A staff list is shown twice in one window: the upper table names a row by its index, the lower one by the record (`:row-key`). The same script sorts the list, adds a person and removes one. [`recordings/row-keys.mp4`](recordings/row-keys.mp4) (18 s) shows it on the terminal backend, [`demo-output.txt`](demo-output.txt) is the output of the last run.

```lisp
(ui:table people columns :key "staff" :row-key (lambda (person) (getf person :id))
                         :selection-mode :single
                         :selected '("p3") :on-select :pick)      ; sends (:pick ("p3"))
```

## Run

```bash
cd harness/ui-row-keys
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-ui-row-keys")' \
  --eval '(harness-demos-ui-row-keys:run-demos)'
```

No display and no network after install; a second or two. `run-demos` returns `NIL` when a check fails.

The video needs Chrome or Chromium (headless) and ffmpeg:

```bash
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-ui-row-keys/record")' \
  --eval '(harness-demos-ui-row-keys.record:record)'
```

## What each section shows

1. **One selection, by index and by key.** After the sort the upper table has another person selected, and after a removal too. The lower one stays with Bo, and with nobody once he has left. A double click made before the sort was on the screen opens the person who was clicked.
2. **An agent names records.** It reads `:row-keys` and selects by key. A key whose record has gone is refused with `:missing-row`.
3. **Two records with one key** are a `ui-tree-error` that names the two rows, not the key.
4. **Failure path: the thread of a run has ended.** `ui-act` signals `ui-dead-thread`; the handler invokes the restart `adopt-run`, and the action is done.
5. **`start-headless-ui`**: a headless run with a thread of its own, used from another one.
