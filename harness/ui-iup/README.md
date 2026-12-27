# ui-backend-iup demo: the gallery in native windows

`harness-demos-ui-iup` runs **ui-backend-iup 0.1.0**, the ui-protocol backend on IUP 4 native widgets (Win32, Cocoa, GTK 3), with its binding **cl-stack-iup 4.0.0.2**. Every program of `ui-protocol/gallery` opens in a real native window and is driven from a second thread by key path. Brief: cl-stack [`docs/capabilities/ui.md`](https://github.com/egao1980/cl-stack/blob/main/docs/capabilities/ui.md), "IUP binding and backend rules (U2)" and "Agent access".

Every value printed comes from the run. The self-checks compare it with what the brief says, and the summary line counts the mismatches. [`demo-output.txt`](demo-output.txt) is the output of the last run. After the `cl-repo` and SBCL banner, its first lines say where the systems came from, their versions and on which system it ran: the last capture is from the published packages on Windows 11, with ui-protocol 0.5.0. This repository's CI does not run the harness demos; the demo is run by hand.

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

The `unlabelled` program has no script, so its run is stopped right after its window appears: a `ui-stop` from another thread while the first commit is still showing the window. An early build of the backend crashed there; the demo found it, and it was fixed before 0.1.0.

## Sizes: a form, and a page that needs scrolling

`harness-demos-ui-iup/sizes` ([`src/sizes.lisp`](src/sizes.lisp)) shows what **ui-backend-iup 0.4.0** changed ([#9](https://github.com/egao1980/ui-backend-iup/issues/9), [#10](https://github.com/egao1980/ui-backend-iup/issues/10)). [`sizes-output.txt`](sizes-output.txt) is the last run (Windows 11, the published packages, with `:film t`), [`sizes.mp4`](sizes.mp4) the film of it.

- **The form.** A field with a label and one without line up. The notes show the `rows` the program asks for, first 3, then 6. The code block, monospace since 0.4.1, shows its 4 lines, then 8; with 2000 lines it stops at 20 and scrolls inside itself.
- **The page.** The program adds steps until the window reaches the work area. It stays on the screen, and the rest of the page is scrolled to. `backend-focus` on a field that is out of view brings it back.
- The work area is 900 x 640 here: the demo's backend class specialises `iup-work-areas`.

**On Windows no window comes to your desktop.** `main` starts a second Lisp on a private desktop (`cl-stack-accesskit/desktop`). On macOS and Linux a window is shown without taking the focus; the demo has not been run there.

```powershell
cd harness\ui-iup
cl-repo.cmd run -- ros +Q run -- --non-interactive --eval "(asdf:load-system :harness-demos-ui-iup/sizes)" --eval "(harness-demos-ui-iup.sizes:main)" > sizes-output.txt 2>&1
```

The film is made by `(harness-demos-ui-iup.sizes:main :film t)`: the same script, with a picture taken after each step. The window draws it into a bitmap (`PrintWindow`), so this part needs Windows, and `ffmpeg` on the `PATH`.

## Drawing: a control of your own on a canvas

`harness-demos-ui-iup/drawing` ([`src/drawing.lisp`](src/drawing.lisp)) uses the binding alone, **cl-stack-iup**, for what 4.0.0.4 added ([#7](https://github.com/egao1980/cl-stack-iup/issues/7), [#2](https://github.com/egao1980/cl-stack-iup/issues/2)). [`drawing-output.txt`](drawing-output.txt) is the last run (Windows 11, the published packages, with `:film t`), [`drawing.mp4`](drawing.mp4) the film of it.

- **IupDraw.** The canvas's `ACTION` callback draws a slider, a button and a wheel: gradient, rounded rectangles, text, a path and a turned coordinate system. `iup-draw-get-image` reads each paint back as a picture. The checks look at its pixels, and the film is made of these pictures.
- **Key codes.** The slider and the button obey `+k-right+`, `+k-shift-right+`, `+k-home+`, `+k-ctrl-e+` and `+k-sp+`. `+k-a+` and `+k-upper-a+` are two keys. The demo calls the `K_ANY` callback IUP holds, as IUP calls it: it sends no key to the system.
- **Hit test.** `iup-draw-path-contains` tells whether a point is inside a path.
- **A failure path.** A library of another version signals `iup-version-mismatch`, and the restart `continue` accepts it.

On Windows it runs on a private desktop, as the sizes demo does. On macOS and Linux a window is shown without taking the focus. The script also passes on Linux (GTK 3, Xvfb); it has not been run on macOS. `ffmpeg` is needed for the film only.

```powershell
cd harness\ui-iup
cl-repo.cmd run -- ros +Q run -- --non-interactive --eval "(asdf:load-system :harness-demos-ui-iup/drawing)" --eval "(harness-demos-ui-iup.drawing:main :film t)" > drawing-output.txt 2>&1
```

## Layout: children where the constraints say

`harness-demos-ui-iup/layout` ([`src/layout.lisp`](src/layout.lisp)) shows the `constrained` container of ui-layout in native widgets, new in **ui-backend-iup 0.6.0** ([#6](https://github.com/egao1980/ui-backend-iup/issues/6)). [`layout-output.txt`](layout-output.txt) is the last run (Windows 11, the published packages), [`layout.mp4`](layout.mp4) the film of it.

- A list of a fixed width, a text that takes the rest and two buttons of one width under it. The window is resized and the children follow; the rectangles are read back from IUP and compared with the equations.
- The program asks for a wider list, then for a wider text: the window grows for it.
- A list of -5 pixels cannot be. The last layout stays, the backend logs the two constraints that contradict each other, and the next layout that can hold is shown.

## Vocabulary: a tree, a list, a slider and the rest

`harness-demos-ui-iup/vocabulary` ([`src/vocabulary.lisp`](src/vocabulary.lisp)) shows the wider vocabulary of ui-protocol in native IUP controls, new in **ui-backend-iup 0.7.0** ([#5](https://github.com/egao1980/ui-backend-iup/issues/5)). [`vocabulary-output.txt`](vocabulary-output.txt) is the last run, [`vocabulary.mp4`](vocabulary.mp4) the film of it.

An agent uses a small mail program through `ui-act`: it opens a folder, chooses two letters, drops one on the archive, moves a slider, a switch and a radio button, filters a combo box and picks a line, and opens and closes a popover. After each step the state is read back from the IUP control.

IUP paints the bar between the two panes with Direct2D, which a picture made with `PrintWindow` does not hold: in the film the bar is white or shows what was there before.

Both run like the sizes demo, on a private desktop on Windows; `:film t` makes the video too:

```powershell
cd harness\ui-iup
cl-repo.cmd run -- ros +Q run -- --non-interactive --eval "(asdf:load-system :harness-demos-ui-iup/layout)" --eval "(harness-demos-ui-iup.layout:main :film t)" > layout-output.txt 2>&1
cl-repo.cmd run -- ros +Q run -- --non-interactive --eval "(asdf:load-system :harness-demos-ui-iup/vocabulary)" --eval "(harness-demos-ui-iup.vocabulary:main :film t)" > vocabulary-output.txt 2>&1
```
