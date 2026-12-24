# A2A retry demo: what may be retried, how often, and what a failed handler leaves

`harness-demos-a2a-retry` shows the restarts of **a2a-protocol 0.6.0** ([a2a-protocol#23](https://github.com/egao1980/a2a-protocol/issues/23)) on the published package. No network: the remote side is a backend class whose transport follows a script of failures, the local side is the in-memory agent.

```lisp
(let ((a2a-protocol:*a2a-retry-policy*
        (a2a-protocol:make-a2a-retry-policy
         :max-attempts 5
         :delay (lambda (attempt) (* 0.01 (expt 2 (1- attempt)))))))
  (a2a-protocol:with-auto-retry
    (a2a-protocol:get-task backend "t1")))
```

[`demo-output.txt`](demo-output.txt) is the last run.

## Run

```bash
cd harness/a2a-retry
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-a2a-retry")' \
  --eval '(harness-demos-a2a-retry:run-demos)' > demo-output.txt 2>&1
```

`run-demos` returns true when every check passes.

## What each section shows

1. **Where `retry` is.** An operation on a transport backend (a subclass of `a2a-backend`) offers `a2a-protocol:retry`; the same operation on the in-memory `a2a-agent` does not, because a second call would run the agent's handler again (`a2a-backend-retryable-p`). `use-value` is offered on both.
2. **`with-auto-retry` follows a policy.** The default (`*a2a-retry-policy*`): three attempts, no delay, transport errors only. A line that is down twice and then up succeeds on the third call; a line that stays down gets three calls and then the `a2a-transport-error` reaches the caller; task-not-found is an answer and is not retried. A bound policy with five attempts and a backoff function. The failure path: after the policy gives up, the caller's own `handler-bind` sees the error and invokes `use-value`.
3. **A handler's error.** A handler that signals leaves the task failed with the condition's text as its status message, in blocking, streaming and background mode. A blocking or streaming caller still gets the error; in the background it is a warning. `use-value` around the handler supplies a reply in its place and the task is not failed.
4. **The interactive `use-value`** reads with `*read-eval*` off: `#.(…)` is a reader error.
