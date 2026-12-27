# TUI demo: background results that show at once

`harness-demos-tui-wake` runs **tui-backend-tty 0.2.0** and **tui-backend-terminal 0.3.0** from GHCR. A small terminal program follows a chain of 100 links; the address of each page is in the one before, so nothing can be asked for ahead of time. The pages are computed at once, with no network: what you see is only how long finished results wait for the program's loop.

[`src/crawler.lisp`](src/crawler.lisp) is the program, [`src/demo.lisp`](src/demo.lisp) the tour. [`demo-output.txt`](demo-output.txt) is the output of the last run, on Windows 11 x86-64 with SBCL 2.6.11 (the lines before section 1 are cut). [`recording/tui-wake.mp4`](recording/tui-wake.mp4) shows the pty session at its own speed.

## Run

```bash
cd harness/tui-wake
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-tui-wake")' \
  --eval '(uiop:quit (if (harness-demos-tui-wake:run-demos) 0 1))'
```

No network after install, and no window. The first start of the second Lisp may compile for a minute or more. The exit code is 1 when a check fails or a section stops on an error.

The crawler on your own terminal: the same command with `(harness-demos-tui-wake:run-crawler)`.

The video (needs Chrome or Chromium, and ffmpeg):

```bash
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-tui-wake/record")' \
  --eval '(harness-demos-tui-wake.record:record)'
```

## What each section shows

1. **The crawler on a real pty**, in a second Lisp; a terminal emulator plays the screen.
   - `p` crawls with wakes ignored, which is how the backend worked before 0.2.0: each result waits for the loop's next poll. `w` crawls with them.
   - `e`: a child process writes a warning to the standard error it inherited, as a native library would. `(make-tty-backend :stderr file)` keeps it off the screen, and it is in the file.
   - The first line on the shell's screen is `(terminal-size)`, asked before any backend was started.
2. **A file that does not open.** `tty-stderr-error` is signalled before the terminal is touched. The program's handler notes it and invokes `continue`; then the same warning lands on the screen and spoils it.
3. **The headless backend**: the same program and 100 pages, in the tests' own terminal.
4. **`terminal-size` of the demo's own process**: `NIL` when its output is no terminal.
5. **A loop of the caller's own** (tui-backend-terminal 0.3.0): `open-headless-tui` gives a terminal without a program, and the demo calls `run-tui` on its own thread. Another thread types, waits for the screen, then `tui-hang-up` ends the input and with it the loop; `run-tui` returns the final model. Failure path: a program that fails on a key typed before the loop began; its error reaches the caller.
