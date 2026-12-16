# Agent demo: approvals, file and shell tools, terminal widgets, prompt caching

`harness-demos-agent` loads its packages from GHCR and runs the demos below. [`demo-output.txt`](demo-output.txt) is the output of the last run. The packages and versions are in [PACKAGES.md](../PACKAGES.md).

## Run

```bash
cd harness/agent
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-agent")' \
  --eval '(harness-demos-agent:run-demos)' > demo-output.txt 2>&1
```

Some steps call a real model and are skipped when none answers. Settings and past runs: [LIVE-MODELS.md](../LIVE-MODELS.md).

## What it shows

- **agent** — "always allow" approvals saved to a rule store and reject-all-pending on a mock-model agent run; the seven file tools (diff previews, actionable failures, root escapes refused, permission resources); widgets on the headless terminal (text input with wide characters and paste, a permission dialog, a follow-tail viewport with spinner and status line); the real-terminal backend on a pty with `stty -g` identical before and after; `prompt_cache_key` sent to the server and the reported usage (this run, on the Unsloth server: `cached_tokens` 2890 of the 2911-token prompt on both requests, read back as `llm-usage-cache-read-tokens`; the agent run on the 27B LM Studio host reported none).
  - **Demo 6, tui-markdown 0.1.0** — a model answer (headings, emphasis, strong, strike, inline code, a link with OSC 8 hyperlink, nested and ordered lists, a code block, an aligned table with wide characters, a quote) parsed to its AST and rendered at 60 and 34 cells in a viewport on the headless driver (the screen text is in the output, with per-run styles); a `markdown-stream` fed in chunks whose committed lines never change; a unified diff with line numbers, `⋮` between hunks and a word-level highlight, and a split layout from a diff-protocol value.
  - **Demo 7, agent-tools 0.2.0 shell tools** — foreground `bash` on the pty executor (ANSI and progress-bar cleaning, stderr merged, `[exit code 3]`, `workdir`, the `+shell-environment+`, stdin at EOF), the head + tail output cap, an unhandled timeout (killed after 0.8 s) and the `shell-timeout` restarts (`continue`, then `run-in-background`); a background job driven with `job_output`, `job_input` (a `read` answered), `job_list`, `job_kill`; the scanner's resources for ten command lines (`cd` tracking, writes, `*` for what it cannot model); a mock-model run where `ls` is allowed, `ls && rm …` is refused by `("bash" "program:rm" :deny)` with its feedback, a background job completes, and an undecided command asks. An allow on `program:ls` alone leaves `bash:ls src` undecided (it asks), so the run allows both `bash:ls*` and `program:ls`; that is the documented rule ("every resource must be decided").
