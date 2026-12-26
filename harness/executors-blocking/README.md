# Blocking sections demo: nested work deeper than the pool

`harness-demos-executors-blocking` shows managed blocking in **cl-stack-executors 0.3.0** ([cl-stack-executors#4](https://github.com/egao1980/cl-stack-executors/issues/4)): a pool that starts another thread for a queued task while a worker waits. Each step prints `thread-pool-stats`. Source: [`src/demo.lisp`](src/demo.lisp), captured run: [`demo-output.txt`](demo-output.txt).

## Run

```bash
cd harness/executors-blocking
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-executors-blocking")' \
  --eval '(harness-demos-executors-blocking:run-demos)' > demo-output.txt
```

No network step besides the cl-repo sync. `run-demos` returns `NIL` when a check fails.

## What each section shows

1. **A fixed pool gets stuck.** 2 workers, 4 nested levels, each task waiting for the next one. The waits have a limit, so the run ends with `future-timeout` instead of hanging.
2. **`:max-workers` 16.** 12 nested levels finish on a pool of 2 workers. The stats show the threads it needed and, after `:keep-alive`, the 2 that stay.
3. **`with-blocking-section`.** The only worker waits on a semaphore that a later task signals. The pool cannot see such a wait by itself; the section tells it.
4. **At the cap.** 10 levels with at most 4 threads: `thread-pool-saturated`, not a silent deadlock. The pool works on afterwards.
5. **The `continue` restart.** Every thread waits for something outside the pool. `executor-submit` signals, `continue` queues the task all the same, and it runs once the waits end.
