# Terminal demo: cl-stack-code fixes a bug in cl-stack-sample

The same task as [`../zed-sample`](../zed-sample/), with cl-stack-code's own interactive mode in a terminal (iTerm2) instead of Zed. The project is a fresh clone of [cl-stack-sample](https://github.com/egao1980/cl-stack-sample) at **`demo/zed-seeded-bug`**, where `%parse-duration` looks the unit letter up without `char-downcase`, so `"1H"` is an "unknown unit" and `parse-duration-reads-units` fails. The prompt is "the tests fail, find and fix the bug".

## Recording

[`recording/terminal-demo.mp4`](recording/terminal-demo.mp4) (63 s, 1600×900), 2026-11-23. cl-stack-code **0.13.2** (lisp-workspace launcher, pre-built executable) with `--model anthropic:claude-opus-5-5`, cl-repo client 0.27.31, iTerm2 at 1920×1080.

| s | |
|-|-|
| 5 | the interactive mode is up: status line `anthropic:claude-opus-5-5 · default · λ image · /Users/Shared/cl-demo/cl-stack-sample/` (the λ marks the session's live Lisp image) |
| 18 | prompt sent; "Working… (Esc to interrupt)" |
| 20 | `cl-repo test`: tests failed for cl-stack-sample/tests |
| 30 | `skill` duration-units |
| 35 | `source-read` of `%parse-duration` (lisp-mcp, the session's image) |
| 45 | `edit-replace` (structural, with the form's hash) |
| 55 | `cl-repo test` and `cl-repo test --system cl-stack-sample/agent`: all pass |
| 58 | the answer: the bug, the one-line fix, the tests |

The fix is [`recording/fix.diff`](recording/fix.diff); keyframes at 3, 14, 30, 45 and 60 s in [`recording/keyframes/`](recording/keyframes/).

## Prepared 2026-12-04: Claude on cl-stack-code 0.17.2

Versions: cl-stack-code **0.17.2** (lisp-workspace launcher default since lisp-workspace#211, pre-built executable), cl-repo client **0.27.73**, model **`anthropic:claude-opus-5-5`**, SBCL 2.6.11 on macOS. A fresh clone of `demo/zed-seeded-bug` (a275c4d), synced, fails exactly one test: `parse-duration-reads-units/3`, `"1H"`, "unknown unit #\H".

Headless run in another fresh synced clone, the key from the workspace `.env` in the environment only:

```bash
CL_STACK_CODE_VERSION=0.17.2 ~/Projects/cl-workspace/.lisp-workspace/scripts/cl-stack-code.sh \
  -p "the tests fail, find and fix the bug" --model anthropic:claude-opus-5-5 --output-format stream-json
```

**`success` in 30.2 s, 6 turns**, no permission denial: `cl-repo test` and `cl-repo test --system cl-stack-sample/agent` (one failure), `cl-repo test` filtered for the failure and `skill duration-units`, `grep unit src/duration.lisp` (which loads the `**/*.lisp` rule), `source-read` of line 24, `edit-replace` with the form's hash (`char-downcase` before the lookup) and `cl-repo test` (all pass), then the answer. An independent `cl-repo test` in the clone afterwards passes. Outputs, redacted (`<project>`, `~`, `<tmp>`): [`headless/stream.jsonl`](headless/stream.jsonl), [`headless/fix.diff`](headless/fix.diff), [`headless/independent-test.txt`](headless/independent-test.txt). 128k input tokens in all, almost all from the prompt cache; 963 output tokens.

Two things to know before recording:

- **The answer does not stream word by word.** The Anthropic API sends its event stream gzip-compressed, and the gzip body reaches cl-stack-code only at EOF ([http-protocol#47](https://github.com/egao1980/http-protocol/issues/47)): each step's text appears at once when the step ends. Tool calls still show up one by one.
- cl-stack-code assumes a 64k context window for Claude ([llm-protocol-anthropic#13](https://github.com/egao1980/llm-protocol-anthropic/issues/13)). Irrelevant for this 25k-token task.

Ready for recording: `/Users/Shared/cl-demo/cl-stack-sample` is a fresh synced clone at the demo branch, with the optional `settings.local.json` (`max_tokens` 32000) kept from the old one (moved to `cl-stack-sample.old-20261123`). To record now:

1. Open the iTerm2 window as in step 4 below with `command "<abs path>/cl-stack-demos/harness/terminal-sample/run-agent.sh"`. It takes the key from `~/Projects/cl-workspace/.env` (or the environment) and starts the launcher, now on 0.17.2.
2. Start ffmpeg, wait for the status line `anthropic:claude-opus-5-5 · default · λ image · /Users/Shared/cl-demo/cl-stack-sample/`, send `the tests fail, find and fix the bug`.
3. Stop after the answer (about 30 s), encode, take keyframes, and commit `recording/` (video, `fix.diff` from `git diff` in the clone, keyframes).
4. Reset the clone for another take: `git -C /Users/Shared/cl-demo/cl-stack-sample checkout -- src`.

## Headless check on cl-stack-code 0.14.0

2026-11-26, after cl-stack-sample was refreshed to the latest stack ([cl-stack-sample#9](https://github.com/egao1980/cl-stack-sample/pull/9)), and `demo/zed-seeded-bug` was rebased onto it, still with one failing test. There was no video and no real model. A fresh clone of the demo branch ran `cl-stack-code -p "the tests fail, find and fix the bug"` (the lisp-workspace launcher at 0.14.0) against a scripted OpenAI-compatible server on 127.0.0.1, with a dummy key. The script had seven steps: `read`, `bash sleep 1; cl-repo test` (refused, as headless runs refuse anything not allowed), `skill duration-units`, `source-read`, `edit-replace` (the `char-downcase` fix), `cl-repo test` for both suites, and an answer. The result was `success`, and an independent `cl-repo test` in the clone passed. This checks the plumbing (cl-stack-code 0.14.0, lisp-mcp 0.7.3 tools in the session image, the sample's skill and rule), not a model.

`run-agent.sh` itself is interactive and needs a real key, so it was not re-run. It starts `~/Projects/cl-workspace/.lisp-workspace/scripts/cl-stack-code.sh`. That launcher pins 0.14.0 from lisp-workspace 064427e (#186) on; an older checkout pins an older cl-stack-code.

## Run it

1. Clone the sample at the demo branch and sync it: `git clone -b demo/zed-seeded-bug https://github.com/egao1980/cl-stack-sample` and `cl-repo sync` in it.
2. Optional, for long turns: `.cl-stack-code/settings.local.json` with `{"modelParams": {"max_tokens": 32000}}` (gitignored).
3. [`run-agent.sh`](run-agent.sh) starts the interactive mode in the clone with the Anthropic provider. It takes `ANTHROPIC_API_KEY` from the environment or, when unset, from the workspace `.env` (`CL_DEMO_ENV`, default `~/Projects/cl-workspace/.env`), so the key never appears on screen. The clone is `CL_DEMO_SAMPLE` (default `/Users/Shared/cl-demo/cl-stack-sample`), the launcher `CL_STACK_CODE_LAUNCHER` (default `~/Projects/cl-workspace/.lisp-workspace/scripts/cl-stack-code.sh`; `CL_STACK_CODE_VERSION` picks its version) and the model `CL_DEMO_MODEL` (default `anthropic:claude-opus-5-5`).
4. Recording: an iTerm2 window made with AppleScript (`create window with default profile command ".../run-agent.sh"`, bounds 0,30 to 1920,1110), the prompt sent to that window's session (`write text … newline no`, then `character id 13`), and ffmpeg's AVFoundation capture cropped to the window (see `../zed-sample` for the command). Set the font size before the agent starts: changing it twice in quick succession left the TUI drawing for the old size until the next resize.
