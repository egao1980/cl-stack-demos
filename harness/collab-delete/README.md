# Collab delete demo: scratch records removed by id

`harness-demos-collab-delete` shows the deletes of **collab-protocol 0.4.0** ([collab-protocol#12](https://github.com/egao1980/collab-protocol/issues/12)) on the in-memory store, from GHCR. The clock is driven by hand, so the output is the same on every run.

19 checks; the summary line reports mismatches. Code: [`src/demo.lisp`](src/demo.lisp). [`demo-output.txt`](demo-output.txt) is the last run, on macOS arm64 with SBCL 2.6.11 and collab-protocol 0.4.0 from GHCR.

## Run

```bash
cd harness/collab-delete
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-collab-delete")' \
  --eval '(harness-demos-collab-delete:run-demos)'
```

`run-demos` returns `NIL` when a check fails or a section stops on an error.

## What each section shows

1. **Board.** `delete-message` by cursor → T, then NIL. The board cursor stays; a deleted cursor is still a valid `:after`; the next post gets a new cursor. Cursor 0 is a `type-error`.
2. **Work queue.** `delete-task` by id; the next open task is taken; ids are never reused. `take-task :id` on the deleted task signals `task-not-found`.
3. **Reservations.** `delete-reservation` needs no lane: the version is free at once for another lane. A published version is no reservation: NIL.
4. **Publish notices.** Deleting the notice keeps the published mark; `mark-published` again posts nothing and → NIL. Reserving the published version signals `version-published`; the `use-value` restart reserves 1.3.0 instead.
