# cl-stack-micro demos

[cl-stack-micro](https://github.com/egao1980/cl-stack-micro) evaluates the model's Common Lisp replies in a live image over Slynk. The history and the system prompt are variables in the image.

## One session in the terminal and browser

[Watch the 38.5-second demo](live/live.mp4) or [run it on Miser](live/README.md). In one session, reproduce the `1H` bug in the terminal, ask OpenAI to fix it from the browser, then add mixed durations and check five examples. Both views stream the answer and can expand the thinking summary independently. Miser runs both Micro and its evaluation image.

## Shared UI on three backends

Micro 0.13.0 uses one ui-protocol program for the terminal, system browser and native IUP window. The prompt stays below the conversation. The footer shows the model, language and usage. [Watch the terminal run](recording/ui.mp4) or [read the captured screens and results](ui-output.txt).

| Browser | Terminal |
| --- | --- |
| ![Micro running a batch in Chrome](recording/ui-browser.png) | ![The same calculation on the terminal](recording/ui-terminal.png) |

The scripted model stores 12, 8 and 22 in `*batch*`. A direct `!(reduce #'+ *batch*)` in the same image returns 42. The demo drives the prompt and Send button through the public UI actions and checks the result on each backend. It needs no API key. WebView starts a loopback server without opening a browser. The optional IUP run uses a hidden window and needs a graphical desktop.

From `harness/micro` with a synced Micro checkout next to `cl-stack-demos` (or set `MICRO_HOME` to its absolute path), run

```sh
sh ui.sh                     # TUI and WebView
MICRO_UI_IUP=1 sh ui.sh      # also exercise IUP
MICRO_UI_IUP=1 sh record-ui.sh
```

The recording command reruns the demo. On macOS, Swift draws the captured 80×24 terminal rows and ffmpeg encodes five screens at two seconds each. The recording shows the terminal only. For interactive use, launch Micro with `--ui tui`, `--ui web` or `--ui iup`.

## Original line-mode demo

The first batch repair was recorded with **Claude Opus 5.5** on **cl-stack-micro 0.1.1** (checkout `4b79563`).

- [Watch the original recording](recording/micro-demo.mp4) (1 min 49 s, real time).
- [Read the session log](demo-output.txt). Prompts and output are comments, the model's code is code, and its thinking appears on `;;` lines.
- The meter showed $0.23.

### What the line prompt shows

- A rule with the turn number, then the prompt in bold.
- A `· step n` marker before each model reply.
- Thinking as dim `;;` lines, then the model's code.
- What the model prints for the user: bright, with a green `│` gutter.
- Values as cyan `=>` lines, the debugger block in red and yellow, the meter line dim.

## What happens

`run.sh` makes `jan.csv` with 2400 records. Record 1841 has the date `2026-13-01`. The lines typed are in [`prompts.txt`](prompts.txt).

1. **Prompt:** write `load-batch`, sum the amounts per month, signal an error on a month above 12, deal with a bad record yourself.
   - The model defines `parse-record` and `load-batch` with two restarts of its own, `USE-MONTH` and `SKIP-RECORD`, and runs the batch.
   - The image stops in the debugger at record 1841, with `load-batch` still on the stack and the file open at that line.
   - The model replies `1`, which picks `SKIP-RECORD`. The batch carries on from line 1842 and returns the totals.
   - It checks what was skipped and prints the totals.
2. **`!(length *history*)`:** code typed by the user goes straight to the image.
3. **Prompt:** keep `load-batch` as a tool and trim the history.
   - The model writes `load-batch.lisp`, compiles and loads it, and runs it again with a handler that picks the restart.
   - It adds a line on how to call it to `*system*`.
   - It replaces `*history*` with a short summary.
4. **Two more `!` lines** show the end of `*system*` and the record kinds left in `*history*`.

Every take goes its own way. In the first one (0.1.0, the version of this directory before this one in git) the model had no restart ready: it redefined the parser in the debugger, sent `(restart-frame 0)` and then picked the new restart. In another it asked the user with `(read-line)`.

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

## Replay after a crash (`replay.sh`)

[`replay.sh`](replay.sh) shows `--replay`, cl-stack-micro 0.7.0 ([#17](https://github.com/egao1980/cl-stack-micro/issues/17)). No model is called: every line is a `!` line, so the run is the same each time. Output: [`replay-output.txt`](replay-output.txt).

1. A session defines `price`, redefines it to signal an error on a negative quantity, and wraps it in `order` with a `USE-ZERO` restart.
2. `(order -3)` stops in the debugger; `0` picks `USE-ZERO`. A `(read-line)` gets the answer `Ada`; `*orders*` is counted up once.
3. `kill -9` ends the harness and its image. No `--save`, so there is no core: only `session.lisp` is left.
4. The log is shown: each record behind a `;;@` tag line, `;;@output :debugger 1` after the error, `;;@code :debugger 1` on the restart reply, `;;@input :answer t` on the answer.
5. `--replay` rebuilds the session in a fresh image: `(list (price 5) *orders* *customer*)` gives `(60 1 "Ada")` again, the redefinition wins, and `(order -3)` lands in the same debugger. No question is asked.
6. `--replay --definitions` runs only the definitions: `(60 0 "Ada")`, the `incf` did not run again.

```bash
MICRO_HOME=/path/to/cl-stack-micro ./replay.sh
```

Works on any Lisp the harness runs on (`MICRO_LISP=ecl`, `abcl-bin`): replay needs no saved core.

## Found while building this

- A refusal from the model looked like an empty reply and ended the run silently. Cause: thinking replayed as assistant text. Fixed in cl-stack-micro; [llm-protocol-anthropic#19](https://github.com/egao1980/llm-protocol-anthropic/issues/19) covers the stop reason.
- [repl-protocol#25](https://github.com/egao1980/repl-protocol/issues/25) and [#26](https://github.com/egao1980/repl-protocol/issues/26): frame restarts and `defun` through eval-in-frame.

## Output bounds and look-ups (cl-stack-micro 0.5.0)

A second demo, with a scripted model (`micro:make-scripted-model`), so it needs no key and gives the same output each run. Code: [`src/bounds.lisp`](src/bounds.lisp), system `harness-demos-micro`. Output: [`bounds-output.txt`](bounds-output.txt), first the user's screen, then what the model got back.

```bash
cd harness/micro
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-micro")' \
  --eval '(harness-demos-micro:run-bounds)' > bounds-output.txt 2>&1
```

1. **A big value.** A 2400-character string comes back cut at `*value-cap*` (2000): `; … 402 more characters cut`.
2. **A raised limit.** `(setf *value-cap* 5000)`; the next reply sees the string whole and puts the cap back.
3. **`*print-length*`.** A 1000-element list stops at 100 elements: the image starts with `*print-length*` 100, `*print-level*` 8, `*print-circle*` t.
4. **Long printed output.** `(setf *output-cap* 300)`, then 400 lines. The screen (display cap 400 here, 20000 by default) shows the head, `; … 3018 characters of printed output not shown …` and the last lines. The model gets a head and a tail with the count cut.
5. **A look-up.** `(describe 'mapcar)` prints to the user's screen. `(with-output-to-string (*standard-output*) (describe 'mapcar))` keeps it with the model as a value.
6. **Failure path: a bad shape.** `(setf *output-cap* :lots)`; the next reply gets `; *output-cap* had a bad shape: put back 300`.
7. **Failure path: the debugger.** A walk over a circular list signals `SIMPLE-ERROR`; the frames and `(eval-in-frame 0 "ring")` print `#1=(:B :C :A . #1#)` with the image's `*print-circle*`; `0` invokes `ABORT`.

## Restart values (cl-stack-micro 0.6.0, 0.9.0)

A third scripted demo: the model picks a restart by number and gives its value in the next reply. Code: [`src/restarts.lisp`](src/restarts.lisp). Output: [`restarts-output.txt`](restarts-output.txt), first the user's screen, then what the model got back. It also shows the repl-protocol 0.10.0 API under it: `restart-info-arguments`, `restart-info-interactive-p` and `repl-invoke-restart … :arguments`.

```bash
cd harness/micro
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-micro")' \
  --eval '(harness-demos-micro:run-restarts)' > restarts-output.txt 2>&1
```

1. **USE-VALUE from `restart-case`, no `:interactive` reader.** The restart line says `0 USE-VALUE (Return a value instead) [value]`. The model replies `0`; the harness answers `; restart 0 USE-VALUE takes a value: reply with one Lisp form`. The next reply `(+ 40 2)` goes to the restart; the call resumes: `=> (42 :RESUMED)`.
2. **USE-VALUE with an `:interactive` reader.** The restart is invoked at once and its own reader asks: `; restart 0 USE-VALUE asks: Value for "xyz":`. The next reply `(* 6 7)` is the answer: `=> (42 :RESUMED)`. repl-protocol 0.10.0 tells this one from 1 with `restart-info-interactive-p` ([repl-protocol#43](https://github.com/egao1980/repl-protocol/issues/43)).
3. **A restart that reads its value itself.** `ASK-ME` takes no arguments and reads `*query-io*`. The model gets the restart's own prompt, `; restart 0 ASK-ME asks: Number please:`; its next reply `(expt 2 10)` is the answer: `=> (1024 :ASKED)`. The user is never asked.
4. **Failure path: an error in the value form.** `(error "no value for ~s" "oops")` opens `DEBUGGER 2`; USE-VALUE of level 1 is still listed there. The model picks it again (`1`), gives `(length "oops")`, and the call resumes: `=> (4 :RESUMED)`.
5. **An ABORT back to level 1, then the value.** The value form `(error "not this one either")` opens `DEBUGGER 2`; `0` is ABORT, back to `DEBUGGER 1`, whose USE-VALUE still says `[value]`. `0` and `(length "twice")` resume the call: `=> (5 :RESUMED)` ([repl-protocol#45](https://github.com/egao1980/repl-protocol/issues/45)).
6. **An empty reply leaves the restart.** The turn ends with the debugger open at the same level; the repl-protocol view lists `restart-info-arguments` and `restart-info-interactive-p` per restart. Slynk's `*ABORT` (`&rest`) shows `:NONE` ([repl-protocol#44](https://github.com/egao1980/repl-protocol/issues/44)).
7. **Next turn.** The output starts with `; restart 0 USE-VALUE not invoked: the debugger level stays open`; `1` picks SKIP: `=> (NIL :RESUMED)`.


## Look-ups as plain forms (cl-stack-micro 0.8.0)

A fourth scripted demo: before changing a function the model asks for its lambda list and its callers with `(arglist 'f)` and `(xref :calls 'f)`, then where it is defined with `(find-definitions 'f)`. These go to [repl-protocol](https://github.com/egao1980/repl-protocol) (`repl-arglist`, `repl-xref`, `repl-find-definitions`), and the answer goes to the model alone: the user's screen shows the forms and the meter, nothing else. Code: [`src/lookups.lisp`](src/lookups.lisp). Output: [`lookups-output.txt`](lookups-output.txt), first the user's screen, then what the model got back.

```bash
cd harness/micro
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-micro")' \
  --eval '(harness-demos-micro:run-lookups)' > lookups-output.txt 2>&1
```

1. **The user's code.** A `!` line compiles and loads `shop.lisp`: `apply-discount` and two callers, `invoice-total` and `quote-price`.
2. **Before the change.** `(arglist 'apply-discount)` gives `(APPLY-DISCOUNT PRICE)`; `(xref :calls 'apply-discount)` gives both callers, one per line, with the file.
3. **Where it lives.** `(find-definitions 'apply-discount)` gives `(DEFUN APPLY-DISCOUNT)` and the file.
4. **The change.** An optional `rate` keeps both callers working: `=> (270 "45.00" 75)`.
5. **Failure paths.** A misspelt name answers `; no function or macro named APPLY-DISCONT`; an xref type the protocol does not have answers `; xref type :WHO-CALLS is not one of :CALLS :REFERENCES …`. The turn goes on; nothing enters the debugger.

Found while building this: Slynk sends a character position, not a line, so a location shows as `shop.lisp (char 87)` ([repl-protocol#47](https://github.com/egao1980/repl-protocol/issues/47)).

## WAT mode (cl-stack-micro 0.10.0)

The same harness with WebAssembly text instead of Lisp ([#33](https://github.com/egao1980/cl-stack-micro/issues/33)): every reply is annotated WAT, run in a live wasm session through [repl-backend-wasm](https://github.com/egao1980/repl-backend-wasm). A scripted model, so no key is needed and every run is the same. Code: [`src/wat.lisp`](src/wat.lisp). Output: [`wat-output.txt`](wat-output.txt): the user's screen, what the model got back, the log, the saved session.

```bash
cd harness/micro
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-micro")' \
  --eval '(harness-demos-micro:run-wat)' > wat-output.txt 2>&1
```

1. **Turn 1.** The model puts three scores in memory with a `data` field, defines `$sum` (a loop over `i32.load`) and `$mean`, and calls it: `=> added func 12 $sum`, `=> added func 13 $mean`, `=> (i32.const 8)`. Its thinking is a `;;@think 1` block above the code. It tells the user through the `micro` host imports: `$print` of a string in memory and `$print_i32`, shown with the `|` gutter.
2. **Turn 2: a trap.** `(call $mean (i32.const 0))` stops in the debugger: `DEBUGGER 1  WASM-INTEGER-DIVIDE-BY-ZERO`, the restarts (`USE-VALUE` and `RETURN-FROM-FRAME` marked `[value]`) and the frames from the backtrace, with `$mean` still on the stack.
3. **Fix in place.** `(frame-locals 0)` gives `$n = (i32.const 0)`; the model redefines `$mean` with a guard and exports it (`=> redefined func 13 $mean`), then `(restart-frame 0)` runs the stopped frame with the new body: `=> (i32.const 0)`.
4. **Saved as `.wasm`.** `--save` writes `session.wasm` after the idle turn: a standard module (`00 61 73 6D 01 00 00 00`), globals and memory as they were.
5. **Resumed.** A new session with `--resume` starts from it: `$mean` of 3 is 8 again (the scores came back as a data segment), `(documentation $mean)` gives the model's comment, the history is back.
6. **Node runs it.** The same file in Node 26, imports stubbed: `mean(3) = 8, mean(0) = 0`.

With a live model: [`wat-live.sh`](wat-live.sh) runs `bin/micro --wat -p "…"` against an OpenAI-compatible server (`MICRO_BASE_URL`, default the workspace's Unsloth endpoint) and writes `wat-live-output.txt`.

### WAT replay after a crash (`wat-replay.sh`, cl-stack-micro 0.11.0)

[`wat-replay.sh`](wat-replay.sh) shows `--wat --replay` ([#34](https://github.com/egao1980/cl-stack-micro/issues/34)). No model is called: every line is a `!` line, so the run is the same each time. Output: [`wat-replay-output.txt`](wat-replay-output.txt).

```bash
MICRO_HOME=/path/to/cl-stack-micro ./wat-replay.sh > wat-replay-output.txt 2>&1
```

1. **A session.** A struct type `$point`, a global, `$origin`. A GC result prints as the WAT that builds it: `=> (struct.new $point (i32.const 0) (i32.const 0))`.
2. **A trap fixed in place.** `(call $avg (i32.const 10) (i32.const 0))` stops in `DEBUGGER 1  WASM-INTEGER-DIVIDE-BY-ZERO`; `$avg` is redefined with a guard and `(restart-frame 0)` gives `=> (i32.const 0)`. Then `$orders` goes up by one and `read_line` takes the answer `Ada` (length 3).
3. **`kill -9`.** No `--save`: only `session.wat` is left. The log shows the debugger replies as `;;@code :debugger 1` and the answer as `;;@input :answer t`.
4. **`--wat --replay`** rebuilds it from a fresh start module: `; replayed 12 code records (full): 12 forms evaluated, 0 skipped, 0 aborted, 0 divergences`. `(struct.new $point (global.get $orders) (global.get $len))` gives `(i32.const 1) (i32.const 3)` again, the guarded `$avg` wins, and no question is asked.
5. **`--wat --replay --definitions`** runs only fields and modules: 5 run, 9 skipped. The globals stay at 0, and `$avg` traps again: the fix was a debugger reply, so it was skipped.
6. Each replay leaves a `;;@note` at the end of the log.

## Choosing restart arguments on Miser

From this directory, run `miser miser-restarts.lisp` with a cl-stack build
that includes [Miser #56](https://github.com/egao1980/miser/issues/56).
Both restarts expect one value. The first needs an explicit argument.
The second supplies its own reader.

| Example | Captured output |
| --- | --- |
| [Choose how to invoke USE-VALUE](miser-restarts.lisp) | [Caller and reader values](miser-restarts-output.txt) |
