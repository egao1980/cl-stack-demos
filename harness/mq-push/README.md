# MQ push demo: mq-backend-amqp subscribe handlers

`harness-demos-mq-push` shows **mq-backend-amqp 0.5.0** push delivery ([mq-backend-amqp#5](https://github.com/egao1980/mq-backend-amqp/issues/5)): pika's `basic_consume(on_message_callback=…)` + `start_consuming()`, done with cl-stack. It starts its own `rabbitmq-server` (a scratch node: own name, ports, data dir, no plugins) and stops it at the end, or uses the broker at `DEMO_AMQP_URL`.

Every result with a known answer is checked. Everything is in [`src/demo.lisp`](src/demo.lisp). [`demo-output.txt`](demo-output.txt) is the last run.

## Run

```bash
brew install rabbitmq       # or DEMO_AMQP_URL=amqp://guest:guest@host:port/%2f
cd harness/mq-push
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-mq-push")' \
  --eval '(harness-demos-mq-push:run-demos)' > demo-output.txt 2>&1
```

With no `rabbitmq-server` on `PATH` and no `DEMO_AMQP_URL` the demo prints `SKIPPED: ...` and returns `T`.

## What each section shows

1. **Push delivery.** `subscribe` with a handler starts one dispatch thread for the backend; five messages published from another connection reach the handler in order, with no poll, and each is acked after its handler (the queue is empty). `close` joins the thread.
2. **A failing handler.** The default `:on-error :requeue` warns `amqp-handler-warning` (printed and muffled by a `handler-bind`), nacks with requeue, and the message comes back with `redelivered-p` T; the second try succeeds. Dispatched by hand with `amqp-process-events`.
3. **`:on-error :signal`.** `parse-integer` fails in the handler: `amqp-handler-error` with its `cause`, restarts `requeue-delivery`, `reject-delivery`, `skip-delivery`; the `handler-bind` picks `reject-delivery`, so the message is nacked without requeue and the queue is empty.
4. **`amqp-unsubscribe`.** `Basic.Cancel`, the dispatch thread is joined; the next message stays on the queue and `poll-messages` takes it.
5. **`amqp-start-consuming`** on a worker thread; a handler calls `amqp-stop-consuming` on the `stop` message and the loop returns the count.
