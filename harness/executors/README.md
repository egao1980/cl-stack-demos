# Executors demo: futures, timeouts, cancel, pmap, shutdown, promises on libuv

`harness-demos-executors` is a tour of **cl-stack-executors 0.2.0** (futures, [cl-stack-executors#2](https://github.com/egao1980/cl-stack-executors/issues/2), PR [#3](https://github.com/egao1980/cl-stack-executors/pull/3)), its secondary system **cl-stack-executors/promises** awaited on **event-backend-libuv 0.2.5** (event-protocol 0.3.1), and a fact-by-fact cross-check against Python's `concurrent.futures`. Everything comes from GHCR.

The tasks run on real threads. Sleeps give work you can time, and gates (a lock and a condition variable) hold a task in `:running` so that "queued" and "running" are deterministic. Every number in [`demo-output.txt`](demo-output.txt) comes from the last run, from the version line on. The cl-repo sync and compile output before it is cut. The demo makes 78 self-checks, and the summary line counts the mismatches. Sections 1 to 10 are in [`src/demo.lisp`](src/demo.lisp), section 11 in [`src/promises.lisp`](src/promises.lisp), section 12 and `run-demos` in [`src/crosscheck.lisp`](src/crosscheck.lisp).

## Run

```bash
cd harness/executors
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-executors")' \
  --eval '(harness-demos-executors:run-demos)' > demo-output.txt 2>&1
```

It needs SBCL, `cl-repo`, and [uv](https://docs.astral.sh/uv/) for section 12 (`uv run --no-project python -I`, standard library only, no package download). Without uv, section 12 prints a note and skips the Python side. There is no network step. A run takes about 25 s, mostly loading. `run-demos` returns `NIL` when a check fails or a section stops on an error.

## What each section shows

1. **Real threads.** 8 jobs of 0.2 s on a 4-worker pool. Each records its start time and thread: two waves (0.00 s and 0.21 s) on `pool-1` .. `pool-4`, wall 0.42 s against 1.6 s serial. `executor-submit` returns a future and `future-value` waits on it. The same jobs on `make-inline-executor` run on the caller's thread inside `executor-submit` (1.63 s), and each future comes back already `:done`.
2. **Future states.** One worker. A is held by a gate, so B and C queue. The table shows `:running` / `:pending` / `:pending`. `future-cancel` C gives T. After the gate opens: `:done` (A's three values come back from `future-value`), `:failed` (B's condition from `future-condition`), `:cancelled`, with `future-done-p` and `future-cancelled-p`.
3. **The same condition object.** A task signals a `boom` made before submit. `executor-submit` doesn't signal. `future-value` re-signals the condition, and it is `eq` to the original, and so is `future-condition`. The only restart `future-value` adds is `use-value`, which returns `:recovered`. The future stays `:failed`. The inline executor stores the error in the future too. Only `error` is caught: a `warn` inside an inline task reaches the caller's `handler-bind`, and the task still finishes.
4. **`future-timeout` and its restarts.** `:timeout 0.1` on a 0.5 s task:
   - no restart: the condition, its message, `future-timeout-seconds`, `future-timeout-future` `eq` to the future, which is still `:running`.
   - `keep-waiting 0.1` each time: 5 signals (4 or 5, depending on timing), then `:slow` at 0.51 s.
   - `keep-waiting nil` (no limit): 1 signal, then the value.
   - `give-up`: `nil` after 0.10 s. The task goes on and a later wait gets `:slow`.
   - `use-value :fallback`: `:fallback`.

   Then `future-condition :timeout` with `give-up`, `:timeout 0` (signals at once on a running task, returns the value of a finished one), and `:timeout -1` (a type error).
5. **Cancel queued work.** One worker held by a gate, Q1 Q2 Q3 queued. Cancelling Q2 gives T, and T again. Cancelling the running task gives NIL, because running tasks are never interrupted. `executor-length` still counts the cancelled Q2 (3) until a worker skips it. Waiting on Q2 signals `future-cancelled` (its future is `eq` to Q2) from `future-value` and `future-condition`, and `use-value` returns `:skipped`. Only Q1 and Q3 ran. Cancelling a finished task gives NIL.
6. **Done callbacks.** The callback on a cancelled future runs right away on the cancelling thread (`main thread`). Three callbacks on a running future run in registration order on the worker (`solo-1`). One added after the future finished runs at once on the caller's thread. `future-add-done-callback` returns the future. A callback that signals an error is `warn`ed and ignored.
7. **`as-completed`.** Submitted a b c d (sleeping 0.3 0.1 0.4 0.2 s), delivered b d a c at 0.11 0.21 0.31 0.41 s. Nine list entries naming four futures make four calls (duplicates dropped). Futures that have already finished are delivered at once. With `:timeout 0.15` for the whole call, `future-timeout` names the first unfinished future (d), and the handler picks a restart: `give-up` (b delivered, returns NIL), `use-value :partial` (returns `:partial`), `keep-waiting nil` (all four delivered).
8. **`wait-all`.** `:all-completed` (3 0, 0.31 s), `:first-completed` (1 1, 0.11 s), `:first-exception` (1 1 with the `:failed` one; with no failure it waits for all), `:timeout 0.1` returns (0 1) and signals nothing, and one future listed three times counts once.
9. **`pmap`.**
   - Delays (0.3 0.2 0.1 0.0) finish in reverse, but the result is in input order, after 0.31 s (0.62 s on the inline executor). `pmap` over NIL is NIL.
   - One worker, items 1..6, item 3 fails. The `boom` reaches the caller `eq` to the task's condition. Items 1..4 ran (4 had started before the failure was seen), and 5 and 6 were cancelled.
   - `use-value` on the failure lets the map go on. The items already cancelled then signal `future-cancelled`, and a second `use-value` gives `(1 2 :replaced 4 :cancelled :cancelled)`. This is the documented contract, and Python has no equivalent.
   - Two workers, delays (0.1 0.1 0.5 0.5), `:timeout 0.3` for the whole call: `give-up` gives NIL at 0.30 s; `use-value :late` gives `(0.1 0.1 :late :late)` at 0.30 s, signalling twice because the deadline is shared; `keep-waiting nil` gives the full list at 0.62 s.
10. **`executor-shutdown`.**
    - The default drains the queue: four queued 0.05 s jobs all run, and it returns after 0.24 s with every future `:done`.
    - A submit after shutdown signals `executor-shutdown-error`. A second shutdown is a no-op.
    - `:cancel-futures t` cancels the three queued futures (their done callbacks see `:cancelled`) and waits 0.21 s for the running one.
    - `:wait nil` returns at once while the task runs, and a later `:wait t` joins the workers.
    - The inline executor refuses work after shutdown too. `executor-runner` (event-protocol's `:executor` shape) now returns the future.
11. **`cl-stack-executors/promises` on libuv.** A real `libuv-backend` loop, with `event-protocol/promises:await` driving it:
    - `future-promise` resolves to 42. The task ran on `pool-4`, and the `bb:attach` callback ran on `main thread`, the loop thread, through `wake-call`.
    - multiple values come through.
    - a failing task rejects with the same condition object (`eq`).
    - a cancelled future rejects with `future-cancelled`.
    - `gather` of four `submit-promise`s of 0.2 s each finishes in 0.21 s.
    - `bb:chain` / `:then` works on a pool result.
    - `await :timeout 0.1` on a 0.5 s task signals `await-timeout`.
    - `event-protocol/promises:submit-promise` works with `:executor (executor-runner pool)` and on libuv's own hop-off pool (`event-submit-libuv-4`, a cl-stack-executors pool inside the backend, now on 0.2.0). A failing thunk there also rejects with the same object.
12. **Cross-check with Python 3.13 `concurrent.futures`.** [`python/futures_scenarios.py`](python/futures_scenarios.py) runs the same scenarios on `ThreadPoolExecutor`, and the Lisp side runs them on cl-stack-executors. Both print 32 facts: parallel results, waves and wall time, `as_completed` order, error identity, timeout then value, cancel queued / running / done, callback order, `map` order, the error and the items that ran, the `map` timeout and when it fired, the `wait` modes, drain and `cancel_futures` shutdown, and submit after shutdown. All 32 agree, with timings rounded to 0.1 s.

## Findings

No bug was found: all 78 checks pass and all 32 facts match Python. One thing worth knowing is in section 9. After `use-value` on a failed `pmap` item, the items cancelled by that failure signal `future-cancelled` one by one, so a handler that only replaces the error is not enough to finish the map.
