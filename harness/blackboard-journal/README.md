# blackboard-journal demo: a journaled board replays as memory had it

`harness-demos-blackboard-journal` runs **blackboard-journal 0.2.0** from GHCR ([blackboard-journal#3](https://github.com/egao1980/blackboard-journal/issues/3)) on blackboard-protocol 0.6.0 and task-protocol 0.9.1. The journal of a board is now written by a section-write interceptor, inside the board's lock and before the commit: one event per update, in the order memory applied them.

Every result with a known answer is checked (11 checks), and the last line reports the mismatches. Everything is in [`src/demo.lisp`](src/demo.lisp). [`demo-output.txt`](demo-output.txt) is the output of the last run, on Windows x64 with SBCL 2.6.11, home paths replaced by `~`.

## Run

```bash
cd harness/blackboard-journal
cl-repo sync
cl-repo run -- ros +Q run -- --non-interactive --no-userinit --eval '(require :asdf)' \
  --eval '(asdf:load-system :harness-demos-blackboard-journal)' \
  --eval '(uiop:quit (if (harness-demos-blackboard-journal:run-demos) 0 1))' > demo-output.txt 2>&1
```

No server and no network after the packages are installed. A run takes about a second. `run-demos` returns `NIL` when a check fails.

## What each section shows

1. **Several writers.** 8 threads add 1 to one section 200 times each (`write-section` with `:merge-fn`). The journal has 1601 write events whose values are 0 to 1600 in order, and `replay-blackboard` gives 1600. On 0.1.0 the append ran after the lock was released: the same load lost events, repeated idempotency keys, or died on a hash table written by two threads.
2. **One update, one event.** A direct `update-sections` that writes two sections and removes one is a single `"update-sections"` event with its `:changes`. A read-only update adds no event. The replayed board is equal.
3. **A merge answered by a restart.** A `:fail-on-conflict` merge whose conflict is answered with `use-parent`. The journal has the parent's update (the one section the merge wrote) and a `"merge-workspace"` event with `:committed t`; replay completes the workspace and keeps the answer. On 0.1.0 the replay raised the conflict again.
4. **A write the journal cannot record (failure path).** Writing a function signals `task-serialization-error` out of `write-section`, and the section keeps its old value: nothing is in memory that the journal does not have. With the `use-value` restart the write goes through; the journal, and so a replay, has the stand-in value.

## Issues found

- [blackboard-journal#5](https://github.com/egao1980/blackboard-journal/issues/5): no snapshots yet, and a replay after `task-protocol:compact-journal` gives an empty board.
- [task-protocol#38](https://github.com/egao1980/task-protocol/issues/38): the in-memory journal's `append-event` slows down with the history and loses events when two threads append without a lock of their own.
- [blackboard-protocol#37](https://github.com/egao1980/blackboard-protocol/issues/37): an interceptor added after the journal's can refuse an update that is already journaled; no way to complete a workspace without merging.
