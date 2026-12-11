# cl-stack-micro demo: a batch fixed in place

[cl-stack-micro](https://github.com/egao1980/cl-stack-micro) is a micro agent harness: the model's whole reply is Common Lisp, evaluated in a live SBCL image over Slynk. There are no tools. The history and the system prompt are variables in the image.

This demo is one recorded session with **Claude Opus 5.5**, run from the cl-stack-micro checkout at commit `17dd1af` (after 0.1.0, before the next release).

- Recording: [`recording/micro-demo.mp4`](recording/micro-demo.mp4) (2 min 15 s, real time).
- Session log: [`demo-output.txt`](demo-output.txt). It is the harness's own log: prompts and output as comments, the model's code as code, its thinking as `;;` lines.
- Cost shown by the meter: $0.26.

## What happens

`run.sh` makes `jan.csv` with 2400 records. Record 1841 has the date `2026-13-01`. The lines typed are in [`prompts.txt`](prompts.txt).

1. **Prompt:** write `load-batch`, sum the amounts per month, signal an error on a month above 12, fix in place if it breaks.
   - The model defines `parse-record` and `load-batch` and runs the batch.
   - The image stops in the debugger at record 1841, with `load-batch` still on the stack and the file open at that line.
   - The model redefines `parse-record` with a `QUARANTINE` restart and sends `(restart-frame 0)`. The frame runs again with the new definition and offers the restart.
   - The model replies `0`. The batch carries on from line 1841 and returns the totals.
   - It prints the totals, and notes the tool in `*system*` on its own.
2. **`!(length *history*)`:** code typed by the user goes straight to the image.
3. **Prompt:** keep `load-batch` as a tool and trim the history.
   - The model writes `load-batch.lisp`, compiles and loads it, and tests it again.
   - It adds a line on how to call it to `*system*`.
   - It replaces `*history*` with a four-record summary.
4. **Two more `!` lines** show the end of `*system*` and the record kinds left in `*history*`.

## Run

```bash
cd harness/micro
./run.sh                 # interactive; type a prompt, or !code
./run.sh -p "…"          # one prompt, then exit
./record.sh              # the recording (macOS, iTerm2, ffmpeg)
```

- Needs `ANTHROPIC_API_KEY` (or a workspace `.env`, see `run.sh`) and a cl-stack-micro checkout in `MICRO_HOME`.
- A model run is not repeatable: another take will solve the task in its own way.
- The image is not sandboxed. `run.sh` starts it in a fresh temp directory.

## Found while building this

- A refusal from the model looked like an empty reply and ended the run silently. Cause: thinking replayed as assistant text. Fixed in cl-stack-micro; [llm-protocol-anthropic#19](https://github.com/egao1980/llm-protocol-anthropic/issues/19) covers the stop reason.
- [repl-protocol#25](https://github.com/egao1980/repl-protocol/issues/25) and [#26](https://github.com/egao1980/repl-protocol/issues/26): frame restarts and `defun` through eval-in-frame.
