# REPL demo: one API over Lisp, Python, JavaScript, shells and PowerShell

`harness-demos-repl` shows **repl-protocol 0.18.1** and its backends. The same generic functions drive:

- a Lisp image: repl-backend-swank 0.5.0
- Python: repl-backend-python 0.5.0
- Node.js and a browser page: repl-backend-cdp 0.4.0 (Chrome DevTools Protocol)
- bash 5, bash 3.2, zsh and a plain sh: repl-backend-shell 0.4.2
- PowerShell 7: repl-backend-powershell 0.4.0

Every step prints the Lisp call and then the real result, so the output reads as a transcript. No model. No network beyond loopback.

- Code: [`src/`](src/). `support.lisp` has `show` (print the form, run it, print the result), scenes and sections. `sessions.lisp` has the table of runtimes. One file per language after that.
- Fixtures: [`fixtures/orders.py`](fixtures/orders.py), [`fixtures/lib.sh`](fixtures/lib.sh). Each run copies them to a fresh directory, printed as `<work>`.
- [`demo-output.txt`](demo-output.txt) is the last run, from the version line on. Home and temp paths are printed as `~` and `<tmp>`.

## Run

```bash
cd harness/repl
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-repl")' \
  --eval '(harness-demos-repl:run-demos)' > demo-output.txt 2>&1
```

- Every package comes from GHCR through `cl-repo`.
- Takes about 50 seconds once the packages are compiled.
- `(run-demos :only '(3 4))` runs chosen sections. A section opens the sessions it needs.
- `(run-demos :pace 1.2)` waits between steps, for a screen recording.
- The exit status is 1 when a scene stopped on an error or a check did not match. The summary lists each one.
- A runtime that is not installed is skipped with a line saying so: `python3`, `node`, Chrome / Chromium / Edge (or `CHROME_PATH`), `bash`, a second bash in `/bin`, `zsh`, `dash` (else `sh`), `pwsh`.
- Without `pwsh` on PATH, section 7 is skipped.
- Chrome starts headless on a fresh profile inside `<work>`, with a mock keychain and without updater, sync and extensions. The demo stops it and removes the profile at the end.

## What each section shows

1. **One API, many runtimes.** `repl-spawn` (or `repl-connect` for the browser page) of each backend, then `repl-eval` of 1 + 2 and `repl-connection-info`: language, implementation, version, pid, context. A short scene in the Lisp image follows: an error is a `debugger-state` with Lisp's own restarts.
2. **The capability matrix, measured.** Rows are `(repl-protocol:known-capabilities)` in the groups of the repl-protocol README. Each cell is `repl-capability-p` of a live connection. Nothing in the table is typed by hand. Under it:
   - what each column is (implementation, version, features)
   - the 31 operations that refuse on dash, and four of them called: each signals `repl-not-supported`
3. **Python: fix and retry.**
   - `repl-load-system` of `orders.py`, then a batch whose third record is bad. The eval returns a `debugger-state`. The frames stay alive.
   - `repl-backtrace`, `repl-frame-locals` of two frames, `repl-frame-source`, `repl-eval-in-frame` reading the bad record, `repl-inspect-condition`.
   - `repl-compile-string … :context "orders"` defines a fixed `parse_record` while the stop is open. Restart 1, `RETRY`, finishes the batch: 38.99.
   - Look-up: documentation, arglist, completions, `repl-find-definitions` with file and line, apropos, describe.
   - The inspector on a dict, into a part and back.
   - `repl-trace` of one function (arguments and return values as `:trace` events), then `:all`.
   - A class compiled twice: the existing instance gets the new methods, and the class object is the same.
   - `breakpoint()` as a live stop: `repl-step` `:into`, `:next`, `:out`, then `CONTINUE`.
4. **Node.js: pause, live edit, restart the frame.**
   - A `debugger` statement stops the eval: frames, scope variables, source line, eval in frame, a step.
   - `:patch-live-frame` is claimed, so `repl-compile-string` with the same `:filename` replaces the code of the paused function (`Debugger.setScriptSource`). `repl-restart-frame` runs it again, and `CONTINUE` returns `'total: 10.00'`.
   - An uncaught exception stops the same way. `repl-restart-frame` there is refused with V8's reason. `ABORT` gives an aborted result.
   - Stepping into and out of a call.
   - Top-level `await`, console output during and between evals, `let` declared twice.
   - Completions on `process.ver`, arglist, describe, find-definitions, apropos, the inspector on an array, trace events, a `vm` context as `:context`.
5. **A browser page.** Headless Chrome started by the demo. `document.title` read and set, the DOM changed and read back, `console.log` output, completions on `document.querySel`. A `TypeError` in page code stops with frames and locals. After `ABORT` the function is defined again and the page gets its third list item.
6. **Shell: a persistent session.**
   - bash 5: variables, functions and the directory stay between evals. The value is the exit status.
   - `:context` is a directory for one call. The session's directory comes back.
   - `repl-load-system` sources `lib.sh`. `repl-find-definitions` gives file and line. `repl-compile-string` redefines a function. Code that does not parse runs nothing and comes back with a located note.
   - `repl-describe` is `type -a`: an alias shadowing a function. Documentation and arglist of builtins, completions, apropos.
   - `repl-macroexpand` as a dry run of `rm -v *.bak ~/{a,b}.tmp "$name".log`: the words after expansion, nothing run. A command substitution and a redirection are refused with `shell-refused`.
   - `repl-trace` of a function, then `:all`: the `set -x` lines arrive as `:trace` events with file, line and function.
   - The inspector on an indexed array, an associative array and an integer.
   - Jobs as threads, a job's later output, `repl-kill-thread`, and the `interrupt` restart of a `repl-timeout` stopping `sleep 30`.
   - The same short tour on bash 3.2 (no associative arrays), zsh and dash. dash has 11 capabilities: find-definitions, macroexpand and inspect refuse there, and `repl-trace :all` still works.
7. **PowerShell.** Objects printed as values, the pipeline and host streams, an error stop with the call stack, frame locals, eval in frame, the inspector on the `ErrorRecord`, look-up (comment-based help, syntax, completions, apropos), the inspector on an array, trace of one function and `:all`.
8. **Other Lisps: capability gaps** (repl-protocol 0.13.0). `repl-capability-gaps` of the SBCL session (none), then one Swank image at a time of ECL, CCL and ABCL (`ros -L <impl>`; a Lisp Roswell lacks is skipped): each prints its gaps with the reason. On ECL and ABCL an error stop, `repl-eval-in-frame` refused with `repl-not-supported` (on ECL it used to crash the image), the fallback `repl-eval … :thread` that sees the stopped thread's binding, `ABORT`, and `repl-restart-frame` refused. CCL evaluates in a frame; its `repl-restart-frame` refuses.
9. **Several requests in one image** (repl-protocol 0.17.0, Swank).
   - `repl-image-events` gives the name of a function in the image. A thread there calls it after the evaluation is over, and the client's listener gets three `:image` events. Data that could not be read here is an error in the image.
   - Two evaluations run at once. `repl-interrupt … :request` stops the older one, the newer one finishes.
   - `repl-inspect-result` of an earlier result, after another evaluation.
   - `repl-disconnect :kill t` ends the image, and its log file is gone too.
10. **Save an image and start it again** (repl-protocol 0.18.0, Swank).
   - `repl-save-image` writes the image to a file, ends it and answers the command that starts it again. `repl-spawn :command` runs that command: the hash table and the function are there.
   - An image stopped in the debugger is refused with `repl-save-error` and runs on. `debugger-state-output` gives what the evaluation had printed before it stopped.
11. **Summary.** Backend versions, each session with its capability count and start time, each section with its status and time, skipped scenes with the reason, failed scenes and mismatches.

## The matrix of this run

```
capability                  Lisp  Python  Node  page  bash  bash3  zsh  sh   pwsh
--------------------------  ----  ------  ----  ----  ----  -----  ---  ---  ----
Eval
  :eval                     yes    yes    yes   yes   yes    yes   yes  yes  yes
  :output                   yes    yes    yes   yes   yes    yes   yes  yes  yes
  :interrupt                yes    yes    yes   yes   yes    yes   yes   ·   yes
  :eval-context             yes    yes    yes   yes   yes    yes   yes  yes  yes
  :namespaces               yes    yes    yes    ·     ·      ·     ·    ·   yes
Load
  :load-unit                yes    yes    yes   yes   yes    yes   yes  yes  yes
  :reload-unit              yes    yes    yes    ·    yes    yes   yes  yes  yes
Redefine
  :compile-string           yes    yes    yes   yes   yes    yes   yes  yes  yes
  :compile-file             yes    yes    yes   yes   yes    yes   yes  yes  yes
  :compiler-notes           yes    yes    yes   yes   yes    yes   yes  yes  yes
  :redefine-function        yes    yes    yes   yes   yes    yes   yes  yes  yes
  :redefine-class-in-place  yes    yes     ·     ·     ·      ·     ·    ·    ·
  :patch-live-frame         yes     ·     yes    ·     ·      ·     ·    ·    ·
Debug
  :break-on-error           yes    yes    yes   yes    ·      ·     ·    ·   yes
  :backtrace                yes    yes    yes   yes    ·      ·     ·    ·   yes
  :frame-locals             yes    yes    yes   yes    ·      ·     ·    ·   yes
  :frame-source             yes    yes    yes   yes    ·      ·     ·    ·   yes
  :eval-in-frame            yes    yes    yes   yes    ·      ·     ·    ·   yes
  :step                     yes    yes    yes   yes    ·      ·     ·    ·   yes
Resume
  :restarts                 yes     ·      ·     ·     ·      ·     ·    ·    ·
  :restart-arguments        yes     ·      ·     ·     ·      ·     ·    ·    ·
  :restart-frame            yes     ·     yes   yes    ·      ·     ·    ·    ·
  :return-from-frame        yes     ·      ·     ·     ·      ·     ·    ·    ·
Inspect
  :inspect                  yes    yes    yes   yes   yes    yes   yes   ·   yes
  :inspect-actions          yes     ·      ·     ·     ·      ·     ·    ·    ·
  :inspect-frame-var        yes    yes    yes   yes    ·      ·     ·    ·   yes
  :inspect-condition        yes    yes    yes   yes    ·      ·     ·    ·   yes
Look-up
  :describe                 yes    yes    yes   yes   yes    yes   yes  yes  yes
  :documentation            yes    yes     ·     ·    yes    yes    ·    ·   yes
  :arglist                  yes    yes    yes   yes   yes    yes    ·    ·   yes
  :completions              yes    yes    yes   yes   yes    yes   yes   ·   yes
  :apropos                  yes    yes    yes   yes   yes    yes   yes   ·   yes
  :find-definitions         yes    yes    yes   yes   yes    yes   yes   ·   yes
  :xref                     yes     ·      ·     ·     ·      ·     ·    ·    ·
  :macroexpand              yes     ·      ·     ·    yes    yes   yes   ·   yes
Trace
  :trace-function           yes    yes    yes   yes   yes    yes   yes   ·   yes
  :trace-all                 ·     yes     ·     ·    yes    yes   yes  yes  yes
  :trace-values              ·     yes    yes   yes   yes    yes   yes   ·   yes
Runtime
  :threads                  yes    yes    yes   yes   yes    yes   yes   ·   yes
  :kill-thread              yes     ·      ·     ·    yes    yes   yes   ·   yes
  :channels                  ·      ·      ·     ·     ·      ·     ·    ·    ·
  :image-events             yes     ·      ·     ·     ·      ·     ·    ·    ·
  :save-image               yes     ·      ·     ·     ·      ·     ·    ·    ·
of 43                        40     31     30    27    23    23    21   11    32
```

Lisp = SBCL 2.6.11, Python = CPython 3.15.3, Node = Node.js v26.15.0 (live edit on), page = Chrome 160, bash = 5.3.20, bash3 = 3.2.57, zsh = 5.9, sh = dash, pwsh = PowerShell 7.7.0.

## Recording

[`record.sh`](record.sh) makes the take, in the way of [`../mcp-terminal/record.sh`](../mcp-terminal/record.sh):

- It compiles the system once, starts ffmpeg (AVFoundation, cropped to 1600×900) and opens its own iTerm2 window.
- It types the run command into that window's session (`write text`). It sends no global keystrokes.
- It waits for the `repl-demo finished` line, stops ffmpeg and closes the window by its id.
- It writes `recording/repl-demo.mp4`, `recording/events.tsv` (one line per section heading) and `recording/final-screen.txt`.
- Settings: `PACE` (default 1.2), `RX`, `ONLY` (for example `"3 4"`), `PROFILE` (an iTerm2 profile; the lines are up to 150 columns wide), `MAXTIME`.
- A full run at pace 1.2 takes about ten minutes. `ONLY` makes shorter takes.

**The take:** [`recording/repl-demo.mp4`](recording/repl-demo.mp4) (313 s, 1600×900, 2026-12-06), `PACE=0.6`, every package from GHCR. Section start times are in [`recording/events.tsv`](recording/events.tsv), the last screen in [`recording/final-screen.txt`](recording/final-screen.txt).

| s | |
|-|-|
| 9 | 1. nine sessions open, 1 + 2 in each |
| 39 | 2. the capability matrix from the live connections |
| 50 | 3. Python: error stop, live frames, fix, RETRY |
| 99 | 4. Node.js: pause, live edit, restart the frame |
| 151 | 5. a browser page |
| 171 | 6. bash, then bash 3.2, zsh and dash |
| 276 | 7. PowerShell |
| 306 | 8. summary: 67 checks, 0 mismatches |

`RX` (default 110) moves the window right, clear of a Dock on the left.

## Findings

The committed run ends with exit status 0: 100 checks, 0 mismatches.

- **Fixed: repl-backend-python 0.1.0 replaced `repl-protocol:parse-location`** ([repl-backend-python#2](https://github.com/egao1980/repl-backend-python/pull/2), 0.1.1). Its package uses `repl-protocol`, and it had its own `(defun parse-location …)`. With both backends in one image, Swank locations came back without file and position, and two checks in section 1 failed. The PowerShell backend had the same clash before its first release. Both now carry a test for it.
- **Fixed: PowerShell `repl-apropos` was too wide.** It also returned program files and unrelated commands. 0.1.0 matches names of functions, cmdlets, aliases and variables.
- **Fixed: Python `repl-trace :all` reported a call that raises as a return** ([repl-backend-python#3](https://github.com/egao1980/repl-backend-python/issues/3), 0.4.3).
- **Fixed: dash had no version** in `connection-info` ([repl-backend-shell#2](https://github.com/egao1980/repl-backend-shell/issues/2)). It is "unknown" since 0.4.1.
- **Fixed: a browser page had no pid and an empty context name** ([repl-backend-cdp#2](https://github.com/egao1980/repl-backend-cdp/issues/2)). The committed run shows both.
- zsh claims no `:documentation` and no `:arglist` (21 capabilities against 23 for bash).
- bash 5 and bash 3.2 claim the same 23 capabilities. They differ in features only: `associative-arrays` and `xtrace-fd`.
- A library prints `;;; Computing Hangul syllable names` to standard output at load time without a newline. The demo starts its first line with `fresh-line`.
