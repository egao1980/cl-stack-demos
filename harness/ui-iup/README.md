# ui-backend-iup demo: the gallery in native windows

`harness-demos-ui-iup` runs **ui-backend-iup 0.1.0**, the ui-protocol 0.3.0 backend on IUP 4 native widgets (Win32, Cocoa, GTK 3), with its binding **cl-stack-iup 4.0.0.1**. Every program of `ui-protocol/gallery` opens in a real native window and is driven from a second thread by key path. Brief: cl-stack [`docs/capabilities/ui.md`](https://github.com/egao1980/cl-stack/blob/main/docs/capabilities/ui.md), "IUP binding and backend rules (U2)" and "Agent access".

Every value printed comes from the run. The self-checks compare it with what the brief says, and the summary line counts the mismatches. [`demo-output.txt`](demo-output.txt) is the output of the last run. Its first line says where the two systems came from and on which system it ran.

**The windows are real.** The demo opens seven small windows, one after the other, and a tray icon for the `windows` program. They are shown with `:show :inactive`, so they do not take the keyboard focus from whoever is using the desktop. The demo closes each one itself, and a run takes about twenty seconds. It needs a display (on Linux, GTK 3 and an X server).

## Run

```bash
cd harness/ui-iup
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require :asdf)' \
  --eval '(asdf:load-system :harness-demos-ui-iup)' \
  --eval '(harness-demos-ui-iup:main)' > demo-output.txt 2>&1
```

On Windows, in PowerShell, the same command on one line with `cl-repo.cmd`:

```powershell
cd harness\ui-iup
cl-repo.cmd run -- sbcl --non-interactive --no-userinit --eval "(require :asdf)" --eval "(asdf:load-system :harness-demos-ui-iup)" --eval "(harness-demos-ui-iup:main)" > demo-output.txt 2>&1
```

That command is also how `demo-output.txt` is captured again. It needs SBCL and `cl-repo`. The forms use keywords, not strings, so the line works through `cl-repo.cmd`. `main` exits with 0 when every program passed and no check failed, and with 1 otherwise. Each program has a 60 second watchdog that ends its loop, so the demo cannot hang.

## What each section shows

1. **The gallery in native windows.**
   - The thread that calls `run-ui` becomes IUP's UI thread and blocks in the IUP main loop. A second thread drives the program with `gallery-agent-script` (`:agent-access :act`): `ui-act` for the `:act` steps, and real time for `:advance` (the clock program's timer is an IUP timer).
   - A window's `:fire` steps (resize, focus, a file drop) are delivered through the callback IUP holds for the window, called as IUP calls it. The demo sends no synthetic input and does not move the focus. App events and shortcuts (`:fire nil`) go through `ui-dispatch`: 0.1 does not deliver them natively.
   - A headless twin takes the same steps. After each step the `ui-tree-text` of the IUP run must equal the twin's; the mount counts as a step. A shown window reports its client size to the program (the `windows` program prints it), so the twin is told the same size.
   - The `form` program prints `ui-tree-text` before and after its script.
   - Native state is read back for a few controls of each program: `iup-native-handle` gives the `Ihandle*` of a node's part by key path, and `iup-get-attribute` of the binding reads it, on the UI thread through `ui-call`. Each line gives the IUP class, the key path, the attribute and its value (`toggle … VALUE = "ON"`, `list … VALUE = "2"`).
   - Each program ends with its `gallery-checks` result and whether the run stopped and IUP closed. The section ends with `gallery on IUP: N of M programs, S of T steps`.
2. **A failure path: the native library is missing.**
   - `load-iup-library :directory` on an empty directory signals `iup-library-not-found`. The demo prints its readers (platform, overlay, files tried) and its report.
   - A handler answers `use-value` with the real library file. `retry` searches again. `continue` returns NIL. The library loaded at ASDF load stays the one in use.
3. **A failure path: no screenshots.** `backend-capabilities` has no `:capture`, so `ui-capture` signals `ui-not-actionable` with reason `:unsupported`.

The demo drops the log-protocol records of the agent actions, since two runs take each step. [`ui-agent/`](../ui-agent/) prints them.

## Known failure in this output

The `unlabelled` program has no script, so its run is stopped right after its window appears. `run-ui` then ends with `ui-backend-error` in `backend-commit` (cause: a memory fault at address 0), and the output says `6 of 7 programs` and the demo exits with 1. The window is closed and IUP is closed all the same. It is a bug in ui-backend-iup 0.1.0: a `ui-stop` from another thread that arrives while the first commit is still showing the window. The demo does not work around it.
