# task-journal demo: appending threads and dropping old events

`harness-demos-task-journal` runs **task-protocol 0.10.0** from GHCR ([task-protocol#38](https://github.com/egao1980/task-protocol/issues/38)). The in-memory journal now takes its own lock, an append no longer copies the task's history, and `delete-task-events-before` drops the events a snapshot replaces.

Every result with a known answer is checked (24 checks), and the last line reports the mismatches. Everything is in [`src/demo.lisp`](src/demo.lisp). [`demo-output.txt`](demo-output.txt) is the output of the last run, on macOS arm64 with SBCL 2.6.10 and a local build of task-backend-sql 0.4.0.

## Run

```bash
cd harness/task-journal
cl-repo sync
cl-repo run -- ros +Q run -- --non-interactive --no-userinit --eval '(require :asdf)' \
  --eval '(asdf:load-system :harness-demos-task-journal)' \
  --eval '(uiop:quit (if (harness-demos-task-journal:run-demos) 0 1))' > demo-output.txt 2>&1
```

No server and no network after the packages are installed. A run takes about a second. `run-demos` returns `NIL` when a check fails.

## What each section shows

1. **Several appending threads.** 4 threads append 300 events each to one task of one journal, with no lock of their own. All 1200 are there, each once, numbered 1 to 1200 in journal order. On 0.9.1 the same load kept 543 to 744 of them and signalled nothing.
2. **The cost of an append.** 20000 and 200000 appends to one task: ten times the events take about ten times the time (8 ms and 104 ms here; the check allows 40 times). On 0.9.1 the 20000 took 1089 ms, because each append copied the history.
3. **Dropping the events before a snapshot.** A caller appends its own snapshot event and passes its `event-seq` to `(delete-task-events-before journal task seq)`: the five older events go, the snapshot stays, another task is untouched, a second call removes nothing, and later events continue the numbering. Then three threads append while a fourth keeps dropping the older half: removed plus left is exactly what was appended.
4. **A wrong `seq` (failure path).** A `seq` that is not an integer signals a `type-error` and removes nothing; answered with the `store-value` restart, the call goes on with the given number.
5. **SQLite snapshots.** The same snapshot and concurrency checks run against task-backend-sql 0.4.0 in a temporary in-memory SQLite database. The snapshot keeps sequence 6 and all 900 concurrent appends are accounted for. See [task-backend-sql#14](https://github.com/egao1980/task-backend-sql/issues/14).
