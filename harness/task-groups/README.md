# Cancel tokens and task groups demo

`harness-demos-task-groups` shows **event-protocol 0.10.0** cancel tokens and task groups ([event-protocol#32](https://github.com/egao1980/event-protocol/issues/32), [#53](https://github.com/egao1980/event-protocol/issues/53)) on **event-backend-libuv 0.2.17** and **event-backend-libev 0.2.9**, all from GHCR. Every task-group scenario has a twin in Python `asyncio.TaskGroup` ([`python/taskgroup_twin.py`](python/taskgroup_twin.py), stdlib only). The demo runs the twin itself with `uv` and prints the asyncio line above the libuv and libev lines. Section 4 cancels a real HTTP request (http-backend-async 0.9.0) to a slow loopback origin, section 5 gets a worker thread out of a blocked socket read (io-socket 0.18.0).

[`demo-output.txt`](demo-output.txt) is the last run, from the version line on (the cl-repo sync and compile output before it is cut). The demo checks itself: 56 checks, 0 mismatches. The defer-order rows are not counted as checks.

## Run

```bash
cd harness/task-groups
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-task-groups")' \
  --eval '(harness-demos-task-groups:run-demos)' > demo-output.txt 2>&1
```

It needs SBCL, `cl-repo` and `uv` (Python 3.12 is fetched by uv when missing). Without `uv` the demo reads the committed [`python/python-output.txt`](python/python-output.txt) instead and says so. The Python side alone:

```bash
uv run --no-project --python 3.12 python python/taskgroup_twin.py > python/python-output.txt
```

A run takes about 15 s. No network: the origin listens on 127.0.0.1.

## What each section shows

1. **Tokens without a loop.**
   - `on-cancel` callbacks run in registration order; one removed with `remove-on-cancel` doesn't run. A second `request-cancel` keeps the first reason. `on-cancel` on a canceled token runs the function at once and returns NIL.
   - `request-cancel` with no reason gives an `event-canceled` "canceled". `check-cancel` signals it (a `handler-bind` on `event-error` sees it, a `handler-case` on `event-canceled` catches it). `check-cancel` of NIL is NIL.
   - A callback that signals doesn't stop the others; its error reaches the caller of `request-cancel`.
   - `:parent`: canceling a child leaves the parent alone. Canceling the parent passes the same reason object to children and grandchildren. `close-cancel-token` unlinks a child first.
   - `cancel-after` with no loop bound signals `event-error`.

   event-protocol signals with plain `error` and sets up no restarts, so there is nothing to invoke here.
2. **Deadlines and `:token` on promises**, on each backend:
   - `(make-cancel-token :timeout 0.05)` on a 1 s `sleep-promise`: `event-timeout` (also an `event-canceled`) at 0.05 s, `event-timeout-seconds` 0.05.
   - `cancel-after` 0.5 then 0.03: the second one replaces the first; a child token gets the parent's deadline reason.
   - `sleep-promise :token` canceled from a timer; `defer-promise :token` canceled before the loop runs (the function never runs).
   - `submit-promise :token`: the promise rejects at the 0.02 s deadline; the 0.2 s thunk on the pool still finishes. Cancellation is cooperative.
   - `(await p :token tok)` returns at the deadline and leaves `p` pending.
   - A token canceled beforehand rejects the promise before the loop runs.
3. **Task groups side by side with `asyncio.TaskGroup`.** One summary line per scenario: outcome, values in spawn order or the failures, and which children completed or were canceled. All nine match asyncio on both backends:
   - `all-ok`: values in spawn order `(a b c)`, whatever order they finish in.
   - `first-failure`: one failure cancels both 1 s siblings; `task-group-error` after 0.01 s.
   - `same-tick-failures`: two children failing in the same tick are both in `task-group-errors`.
   - `one-canceled`: a child canceled alone (`cancel-promise` on its `spawn-task` promise, `task.cancel()` in Python) is no failure; its value is NIL.
   - `nested`: a failing inner `task-group` (`:token` of the outer child) is one `(group ...)` entry of the outer error.
   - `group-timeout`: `with-task-group (g :timeout 0.05)` against `asyncio.timeout(0.05)`.
   - `thread-cancel`: another thread cancels the group's `:token` through `wake-call` (`call_soon_threadsafe` in Python); `request-cancel` runs on the loop thread.
   - `closed`: `spawn-task` while the group is canceling, and after it is done, signals `task-group-closed` (Python: `RuntimeError`); `task-group-state` is `:done`.
   - `ignores-token`: a child whose work runs on a thread is rejected at once; its work finishes later in both.

   Before the scenarios, three `defer`s (a, b, c) run a b c on both backends, as `loop.call_soon` does. `spawn-task` starts children in spawn order (x y z) on both.
4. **Cancelling real work.** A raw-socket origin on 127.0.0.1 answers 2 s after it reads the request and watches the socket while it waits. Each request runs through http-backend-async `send-async` in a group with `:timeout 0.2`. Two ways to write the child (since http-protocol 0.11.0 a request also takes `:token` itself, [http-protocol#73](https://github.com/egao1980/http-protocol/issues/73)):
   - a) returns the request's promise and ignores its token: the group gives up at 0.20 s, but the request runs on, gets its 200 at 2.0 s, and the origin answers.
   - b) bridges by hand, `on-cancel` → `cancel-request`: the socket closes at the deadline and the origin sees the client hang up at 0.20 s; the request callback never fires.

   Both on libuv and on libev (http-backend-async on the bound loop of either backend).
5. **A worker thread blocked in a read** ([event-protocol#53](https://github.com/egao1980/event-protocol/issues/53)). The worker blocks in `read-byte` with no timeout. From its own thread it has registered `deadline-stream-shutdown` with `on-cancel`; it knows the token and no loop. On each backend:
   - a) the server stays silent: the token's 0.2 s deadline runs the shutdown on the loop's thread, the read ends, and `check-cancel` signals `event-timeout` in the worker.
   - b) the server answers at once: `remove-on-cancel` returns T, so the shutdown never runs.
   - c) the token is canceled before the worker registers: the shutdown runs at once on the worker's own thread.
   - d) the short way since io-socket 0.18.0 ([io-protocol#28](https://github.com/egao1980/io-protocol/issues/28)): the worker reads, or accepts, inside `(with-io-cancel (token) …)` and a timer on the loop cancels the token. No callback to register, and the stream still reads afterwards, the listener still accepts.

## Issues

- [event-backend-libuv#42](https://github.com/egao1980/event-backend-libuv/issues/42) and [event-backend-libev#31](https://github.com/egao1980/event-backend-libev/issues/31) (`defer` ran callbacks newest first; the second was filed from this demo) are fixed in the versions used here.
