# Decisions demo: typed questions, calibration, images and boxes

`harness-demos-decisions` uses **decision-protocol 0.4.0**, **decision-backend-http 0.4.0**, **eval-protocol 0.4.0** and **llm-protocol-openai 0.13.0** from GHCR. Sections 1 to 3 and 7 ask real models on this machine; sections 8 and 9 ask Gemini, OpenAI and Jev when their keys are set. Sections 4 and 5 show the request for a hosted service; the reply is canned, no key is needed and nothing is sent. The code is in [`src/demo.lisp`](src/demo.lisp), the last run in [`demo-output.txt`](demo-output.txt) (macOS arm64, SBCL 2.6.11, llama.cpp 1.2.0).

## Run

```bash
llama-server -hf ggml-org/Julia-1-GGUF --port 8019 &                      # 144M decision model
llama-server -hf bartowski/SmolLM2-135M-Instruct-GGUF:Q4_0 --port 8020 &  # optional, section 7
cd harness/decisions
HARNESS_CHAT_URL=http://127.0.0.1:8020/v1 \
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-decisions")' \
  --eval '(harness-demos-decisions:run-demos)'
```

`HARNESS_DECISION_URL` and `HARNESS_DECISION_MODEL` select another `/v1/systemone` server and model.

`GEMINI_API_KEY`, `OPENAI_API_KEY` and `TYPESAFE_API_KEY` turn on sections 8 and 9 (about 5,000 input tokens in all). They come from the environment, or from the file named by `HARNESS_DOTENV`, read with `cl-stack-config:load-dotenv`. The first https call compiles the HTTP/2 library; its messages are cut from `demo-output.txt`.

## Sections

1. **Three typed questions in one request.** Yes/no, choice and score, each with its full probability mass.
2. **Checks that need no labels.** `coherence-gap` asks each ticket for "damaged" and "not damaged"; the two should add up to 1. `decision-flip-rate` compares one bundled request with one request per question. This small model does not flip, but its two answers miss 1 by 0.755 on average, so its probabilities cannot be used as they are.
3. **A calibration map.** `fit-platt-map` on 12 hand-written tickets, measured on the other 12. A Brier score of 0.5 is a coin flip here (two outcomes), so the raw model is worse than one and the map brings it back to about that.
4. **Image and box.** What the Jev backend sends for an image in the state, a yes/no question and a box question; the box in pixels.
5. **OpenAI Decisions.** The same calls in the other format, with one question refused and the other answered.
6. **Failures.** A box question refused before the call, a 429 answered on the second try through `retry`, and an answer without its probability: an error, not 0.
7. **A chat model as a decision model.** `decision-protocol/llm` reads the letters' token probabilities. SmolLM2-135M gets 13 of 24 right, and the fitted temperature is at its upper bound: the fit says the model knows nothing about this question.
8. **Hosted services, live.** The ticket and a drawn picture ([`data/shapes.png`](data/shapes.png)) go to Gemini Decision 2, OpenAI's `gpt-6-luna` and Jev 1.16: all see the red circle and none sees a green triangle. Jev also puts a box around the circle, within 10 pixels of where it was drawn.
9. **A spoken call, a PDF, and the order of the options, live.** Gemini hears in [`data/call.wav`](data/call.wav) (synthetic speech) that the broken mug is blue, and reads in [`data/invoice.pdf`](data/invoice.pdf) that the invoice is paid. `permute` asks OpenAI the same question with the options in three orders; the answer stays, its probability moves by up to the printed amount.
