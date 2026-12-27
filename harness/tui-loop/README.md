# TUI demo: a program that lends its terminal, and richer tables and bars

`harness-demos-tui-loop` runs **tui-protocol 0.8.0** from GHCR: what 0.5.0 to 0.8.0 added. The last section starts a small program in a second Lisp on a real pty (`tui-backend-tty`), and a terminal emulator plays the screen.

[`src/desk.lisp`](src/desk.lisp) is the program, [`src/demo.lisp`](src/demo.lisp) the tour. [`demo-output.txt`](demo-output.txt) is the output of the last run, on macOS arm64 with SBCL 2.6.11 (the lines before section 1 are cut). [`recording/tui-loop.mp4`](recording/tui-loop.mp4) (20 s) shows the pty session.

## Run

```bash
cd harness/tui-loop
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-tui-loop")' \
  --eval '(harness-demos-tui-loop:run-demos)'
```

No network after install; a few seconds. `run-demos` returns `NIL` when one of its 20 checks fails or a section stops on an error. The child is a `sh` script, so it needs a Unix; it was run on macOS only.

The desk on your own terminal: the same command with `(harness-demos-tui-loop:run-desk)`.

The video (needs Chrome or Chromium, and ffmpeg):

```bash
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-tui-loop/record")' \
  --eval '(harness-demos-tui-loop.record:record)'
```

## What each section shows

1. **Tables.** Two `:ratio` columns share the width, a footer row, rows in turn on a darker ground, one coloured word per row (`text-run` cells). At 60 and 36 columns.
2. **`:bar-format`.** Two of tqdm's templates; the results equal tqdm 4.70.1. Failure path: an unknown field signals `meter-format-error`, and `use-value` puts a word there.
3. **`tui-end`.** Called once, with `:quit` or `:error`; after an error the caller still gets the condition. An error in a `task` function ends the run the same way. A message from another thread arrives while a tick is 60 s away.
4. **The desk on a pty.**
   - Completion candidates that load slowly: `text-input-refresh-completion` opens the menu when they arrive.
   - `^O`: `tui:suspend` gives the terminal to a child process. The child finds it in line mode, reads a line, and the line comes back as a message.
   - The window gets wider while the child runs: the desk gets a `resize-message` and draws the whole screen again.
   - `^X`: a child that fails. The handler in `run-desk` invokes `continue`, and the desk goes on.
   - `^B`: a progress bar with its own `:bar-format`.
   - A tab in the note goes to the next tab stop.
   - `^Q`: `tui-end` writes to the shell's screen, after the terminal was given back.

## Issues found

- The inverse status line stopped where its text ended ([tui-protocol#26](https://github.com/egao1980/tui-protocol/issues/26)); fixed in 0.8.0, and checked here.
- tui-backend-tty and tui-backend-terminal did not implement `backend-wake` ([tui-backend-tty#10](https://github.com/egao1980/tui-backend-tty/issues/10), [tui-backend-terminal#3](https://github.com/egao1980/tui-backend-terminal/issues/3)), so a sent message waited up to 50 ms; fixed in 0.2.0 of both, shown in [`tui-wake`](../tui-wake/).
