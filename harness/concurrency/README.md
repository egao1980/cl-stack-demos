# Concurrency demo: threads, locks, semaphores, condition variables, weak tables, stack guard

`harness-demos-concurrency` is a tour of **concurrency-protocol 0.4.0** from GHCR ([cl-stack#883](https://github.com/egao1980/cl-stack/issues/883)): portable threads, locks, semaphores, condition variables and weak hash tables written per Lisp for SBCL, CCL, ECL, ABCL and Miser, with no bordeaux-threads. Where a Lisp has the exact operation, locks and semaphores use its own object; everything else runs on grant tokens (a waiter parks on a token, and whoever frees the resource hands it over).

Every result with a known answer is checked (49 checks), and the summary line reports the mismatches. Everything is in [`src/demo.lisp`](src/demo.lisp). [`demo-output.txt`](demo-output.txt) is the output of the last run, on macOS arm64 with SBCL 2.6.11, concurrency-protocol 0.4.0 from GHCR, home paths replaced by `~`.

## Run

```bash
cd harness/concurrency
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-concurrency")' \
  --eval '(harness-demos-concurrency:run-demos)' > demo-output.txt 2>&1
```

No server and no network after the packages are installed. A run takes about two seconds. `run-demos` returns `NIL` when a check fails or a section stops on an error.

## What each section shows

1. **Which Lisp, which paths.** `concurrency-implementation`, and `concurrency-features`: which operations run native or on tokens here. `current-thread` is the same object every time.
2. **Threads.** `join-thread` returns all values, to every joiner. A thread that dies on an unhandled error: `join-thread` signals `thread-failed`, whose `thread-failed-cause` is that error; `use-value` returns a value instead. `join-thread :timeout 0.1` signals `join-timeout`; `retry` waits again, `use-value` gives up.
3. **Mutual exclusion.** 8 threads × 2000 read / `thread-yield` / write increments: without a lock most updates are lost (13435 of 16000 in the committed run); under `with-lock` the count is exact. Another thread's `acquire-lock :wait nil` on a held lock is `NIL`. `lock-already-owned` for a nested plain lock, `lock-not-owned` for a release without a hold, and a recursive lock nesting three levels.
4. **`with-lock :timeout`.** A "holder" thread keeps the lock for 0.6 s. `with-lock :timeout 0.25` signals `lock-timeout`; the `retry` restart waits again until the lock is free and the body runs. With `use-value :busy-try-later` the form returns that value and the body never runs.
5. **A semaphore bounds concurrency.** 10 "download" threads share `(make-semaphore :count 3)`: at most 3 run at once, and all permits come back. An empty semaphore with `:timeout` returns `NIL`.
6. **A bounded queue on condition variables.** Capacity 4, 3 producers × 100 items, 3 consumers; `put` waits on "not-full", `take` on "not-empty", `condition-wait` in a loop, notify outside the lock. Every item is consumed once and the queue never goes past 4. `condition-wait :timeout` with no notify returns `NIL` with the lock held again.
7. **`interrupt-thread` and `destroy-thread`.** The interrupt function runs inside the target ("poller"). `destroy-thread` unwinds it: its `unwind-protect` cleanup runs, `join-thread` signals `thread-failed` with no cause, and an interrupt to the dead thread returns `NIL`.
8. **Special bindings in new threads.** A new thread sees global values, not the caller's `let`; `*default-special-bindings*` apply, `:initial-bindings` win, and a `setf` inside the thread leaves the global value alone.
9. **A weak intern table shared by threads.** `(make-weak-hash-table :test 'equal :weakness :value)` with a lock around it: 8 threads intern the same route and all get one object. 1000 routes that nobody keeps leave the table after some garbage; the one in use stays. `:weakness :key` with `:test 'equal` is a `type-error`, and the `store-value` restart gives a table with `eq`.
10. **A handler that exhausts the stack.** One server thread, five requests, two of them with endless recursion. `(call-with-stack-guard function)` (0.4.0) lets `handler-case` see the `storage-condition` and the thread answers the next request. SBCL, CCL and Miser do this anyway; on ABCL 1.9.3 the thread could be lost.

## Issues found

- [concurrency-protocol#3](https://github.com/egao1980/concurrency-protocol/issues/3): no exported way to ask which operations are native on this Lisp. Fixed in 0.3.0: `concurrency-features`.
