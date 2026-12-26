# LLM telemetry

What `llm-protocol/telemetry` records about a model call, with a canned
backend: no server, no API key. Run it in this directory with llm-protocol
0.15.0 or later.

```sh
cl-repo run -- sbcl --non-interactive --no-userinit \
  --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-llm-telemetry")' \
  --eval '(harness-demos-llm-telemetry:run-demos)'
```

The [captured output](demo-output.txt) has four parts:

1. A streamed call with content capture off, the default. Tokens, cost and
   time to the first chunk are there; the prompt and the answer are not.
2. The same with `*capture-llm-content*` on. The default redaction policy
   removes the API key in the prompt, and the older turn is cut to fit
   `*llm-content-size-limit*`.
3. A rate-limited call. The handler picks the `retry` restart; each attempt
   has its own span, the second with `llm.request.attempt = 2`. The provider's
   error text, which repeats the prompt, is not recorded.
4. A stream the caller leaves half way: the span still ends, as `canceled`.

The demo checks these claims and stops with an error if one fails.
