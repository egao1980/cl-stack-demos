# Collab demo: lanes, version reservations, a board and a work queue

`harness-demos-collab` is a tour of **collab-protocol 0.7.0** ([collab-protocol#1](https://github.com/egao1980/collab-protocol/issues/1)) and its SQLite store **collab-backend-sql 0.6.0** ([collab-backend-sql#1](https://github.com/egao1980/collab-backend-sql/issues/1)), both from GHCR: records for agents that share machines and repositories. Sections 1 to 4 run on the in-memory store, sections 5 to 7 on SQLite files in the temporary directory (removed at the end). The clock is driven by hand, so the output is the same on every run. The stores keep records only and never run a task.

Every result with a known answer is checked (52 checks); the summary line reports mismatches. Sections 1 to 4 are in [`src/demo.lisp`](src/demo.lisp), section 5 in [`src/sql-store.lisp`](src/sql-store.lisp), section 6 in [`src/records.lisp`](src/records.lisp), section 7 in [`src/bids.lisp`](src/bids.lisp). [`demo-output.txt`](demo-output.txt) is the last run, on macOS arm64 with SBCL 2.6.11, collab-protocol 0.7.0 and collab-backend-sql 0.6.0 from GHCR.

## Run

```bash
cd harness/collab
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-collab")' \
  --eval '(harness-demos-collab:run-demos)'
```

No network after the packages are installed. A run takes about a second. `run-demos` returns `NIL` when a check fails or a section stops on an error.

## What each section shows

1. **Hosts and lanes.** Two hosts, lanes announced with repo, checkout path and pids. `who` by pid, by a path inside a checkout, by repo across hosts. A second lane in the same checkout: the record is stored and `checkout-shared` is a warning (muffled). Expiry by the store clock; a heartbeat on an expired lane signals `lane-not-found`.
2. **Version reservations.** `next-version` keeps the bump level. A second lane asking for a held version gets `version-held`; the `take-next-version` restart reserves the next free one. `mark-published` posts a board notice; asking for a published version gets `version-published`, and `use-value` reserves another. A bad version string is a `type-error`.
3. **Board.** Topics and cursors, read with a topic filter. A long-poll `wait-messages` in another thread: a post on another topic does not wake it, the matching post does. A timeout returns `NIL`. A message carrying a function is refused (`type-error`, nothing posted).
4. **Work queue.** Tasks with needs; a host takes the oldest task its offers fit. Taking a taken task signals `task-already-taken`; the `take-next-task` restart gives the next fitting task. Only the taker may report (`task-not-held`). A report posts a notice to the asker's lane; a release puts the task back to open.
5. **SQLite store.** Store A writes hosts, a lane, a reservation, a task and a message, then closes. Store B opens the same file and finds them all. Store C, a second object on the file, takes the task and B sees it taken. C's lane asks for the version A's lane holds: `version-held`, then `take-next-version` gives 0.6.0. A `wait-messages` on B wakes for the report made through C. A file with a newer schema is refused with `schema-version-mismatch`.
6. **Records as plain data.** `store-records` gives everything in a SQLite file as rows; `load-records` puts them into a store that keeps a log of its own (a subclass of `memory-store` with a method on `commit-records`). Cursors go on and what a lane has read is not news again. Every op is one log entry. When the log has no room (`log-full`), the op did not happen; the restart `make-room` lets it. A store made from the rows and the log has the same records.
7. **Bids.** A task asks for bids, by cost and then by time, and needs at least 8 cores and one of two systems. The cheapest bid does not fit and never wins; of the two others the earlier result does. `take-task` passes over the task, and by id it signals `task-wants-bids`, whose restart `take-next-task` takes the next open one. Before the deadline only the asker may ask for the award (`bids-open`). `explain-task` says what a bid lacked or on what it lost. The winner gives the task back and the next bid gets it. Equal bids give the same award in any order.
