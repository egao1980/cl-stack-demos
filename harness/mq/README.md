# Message queue demo: end a subscription

`harness-demos-mq` shows `unsubscribe` of **mq-protocol 0.3.0** ([mq-protocol#6](https://github.com/egao1980/mq-protocol/issues/6)) with the in-memory backend, **mq-backend-amqp 0.8.0** and **mq-backend-kafka 0.2.4** from GHCR.

Each result is compared with the expected one, and the last line counts the mismatches. The code is in [`src/demo.lisp`](src/demo.lisp), the output of the last run in [`demo-output.txt`](demo-output.txt).

## Run

```bash
cd harness/mq
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-mq")' \
  --eval '(harness-demos-mq:run-demos)' > demo-output.txt 2>&1
```

Sections 1 to 4 need no server. Section 5 needs a RabbitMQ: set `DEMO_AMQP_URL=amqp://user:password@host/`. Without it the section says it was skipped, as in the committed output.

## What each section shows

1. **Subscribe, then unsubscribe.** The handler gets the first message. After `unsubscribe` the topic queues for `poll-messages` again. A second `unsubscribe` returns `NIL`.
2. **A handler ends its own subscription** after two messages; the other two wait for a poll.
3. **A delivery still open when the subscription ends.** It can still be settled: `nack :requeue t` puts it back, and the next consumer gets it marked as redelivered.
4. **Failure: a backend that only pulls.** Kafka's librdkafka driver has no push delivery. `unsubscribe` signals `mq-error`, and the restart `use-value` answers in its place.
5. **RabbitMQ.** `unsubscribe` sends `Basic.Cancel`. A message published afterwards stays in the queue for a poll.
