# ui-backend-tui demo: the gallery in a terminal

`harness-demos-ui-tui` runs **ui-backend-tui 0.8.2**, the ui-protocol backend that draws the node tree in terminal cells through tui-protocol. The same `ui-init` / `ui-update` / `ui-view` program that opens a window on the webview or IUP backends runs in a terminal. Brief: cl-stack [`docs/capabilities/ui.md`](https://github.com/egao1980/cl-stack/blob/main/docs/capabilities/ui.md), "Terminal backend rules (U6)" and "Agent access".

Every value printed comes from the run. The self-checks compare it with what the brief says, and the summary line counts the mismatches. [`demo-output.txt`](demo-output.txt) is the output of the last run. Its first lines (the `cl-repo` and SBCL banner and the compiler's lines before them are cut) say where the systems came from, their versions and on which system it ran: the last capture is from the published packages on Windows 11, with ui-protocol 0.27.1, tui-protocol 0.12.0, ui-wire 0.11.0 and ui-layout 0.7.0. This repository's CI does not run the harness demos; the demo is run by hand.

**The demo itself uses no console.** Every screen in the output is a text capture of an in-memory terminal, so the demo runs the same on any OS and under a redirect. The runs on real consoles are captured apart: see [On a real console](#on-a-real-console).

Five films, made from the cells the backend draws:

- [`recordings/file-desk.mp4`](recordings/file-desk.mp4) (26 s), section 6: a file desk worked from the keyboard.
- [`recordings/invitation.mp4`](recordings/invitation.mp4) (28 s), section 7: an agent edits a text field beside the person who types in it.
- [`recordings/reader.mp4`](recordings/reader.mp4) (23 s), section 8: a layout by constraints while the terminal goes from 68 columns to 22 and back.
- [`recordings/two-terminals.mp4`](recordings/two-terminals.mp4) (27 s), section 9: two terminals side by side on one run.
- [`recordings/approval.mp4`](recordings/approval.mp4) (20 s), section 10: an agent asks to delete folders, a person moves the choice and answers.

## Run

```bash
cd harness/ui-tui
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require :asdf)' \
  --eval '(asdf:load-system :harness-demos-ui-tui)' \
  --eval '(harness-demos-ui-tui:main)' > demo-output.txt 2>&1
```

On Windows, in PowerShell, the same command on one line with `cl-repo.cmd`:

```powershell
cd harness\ui-tui
cl-repo.cmd run -- sbcl --non-interactive --no-userinit --eval "(require :asdf)" --eval "(asdf:load-system :harness-demos-ui-tui)" --eval "(harness-demos-ui-tui:main)" > demo-output.txt 2>&1
```

That command is also how `demo-output.txt` is captured again. It needs SBCL and `cl-repo`. The forms use keywords, not strings, so the line works through `cl-repo.cmd`. `main` exits with 0 when every gallery program matched and no check failed, and with 1 otherwise. A run takes a few seconds.

The films are made by a headless Chrome or Chromium and ffmpeg; no terminal window opens:

```bash
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require :asdf)' \
  --eval '(asdf:load-system :harness-demos-ui-tui/record)' \
  --eval '(harness-demos-ui-tui.record:record)'
```

`(harness-demos-ui-tui.record:record '("two-terminals"))` makes one of them.

## What each section shows

1. **The gallery in a terminal, with text captures.**
   - Every program of `ui-protocol/gallery`, with `:vocabulary` and `:selection`, is mounted on a `ui-tui-backend` (72 x 20 cells, virtual clock) with no loop: the caller's thread steps the run.
   - The screen after the first commit is printed with `ui-tui-screen`; then the program takes its `gallery-agent-script` (`ui-act` for the `:act` steps, `ui-dispatch` for platform reports, the virtual clock for `:advance`), and the screen is printed again.
   - A headless twin takes the same steps. After the mount and after each step the backend's own tree (`ui-tui-snapshot`), the commit number and `ui-tree-text` must equal the twin's. The section ends with `gallery in the terminal: N of M programs, K of L states equal the headless twin`.
2. **Keys become node events; an agent drives the same run.**
   - A small sign-up program on a 40 x 8 terminal. Key messages go in through `ui-tui-input`; what comes out is the list of node events the run took (`:change "Ada"`, `:change t`): the program never sees a raw key.
   - `ui-tui-focus` and `ui-tui-focus-order` show the focus rules at work: the disabled button joins the Tab order once the name is typed.
   - The agent's side of the same run: `ui-tree-text`, `ui-act` by key path, `backend-capabilities` with `:capture :text`, and `ui-capture` as text: the rows of a node's rectangle, and the whole screen for a window.
   - The key rules are logic-protocol data: one added fact, `(rule (:binding :button "F2" :click))`, makes F2 press the focused button.
3. **A real tui-protocol loop on the in-memory terminal.**
   - The same program hosted with `make-ui-tui-program` under `tui-backend-terminal:make-headless-tui` on the pure-Lisp emulator: frames go out as VT bytes through tui-protocol's renderer, typed keys come in through its decoder.
   - The loop's thread is the UI thread. The demo's thread types with `tui-type`, acts with `ui-act`, reads the emulator's screen, is refused by `ui-tui-screen` (`ui-wrong-thread`), and ends the loop with `ui-stop`.
4. **A failure path: a node with no terminal form.** A gallery program holds a `drawing-view`. The backend declares it unsupported, so ui-protocol signals `ui-unsupported-node`; the demo prints the condition and its restarts, then the screen after `use-placeholder` and after `skip-node`.
5. **A failure path: a rejected key rule.** A rule logic-protocol rejects signals `logic-syntax-error` from `make-ui-tui-backend`, not at the first key press. With the `drop-rule` restart the backend is made without it and works.
6. **The wider vocabulary, worked from the keyboard.** The program of the video ([`src/files.lisp`](src/files.lisp)): a tree of folders and a list of files in a split, a combobox, a popover, a context menu, a slider, a switch, a progress bar.
   - Each step prints the events the run took and the screen: a popover opens and closes, two files are chosen with Space and Shift+ArrowDown, Shift+F10 opens the menu of the list, typing in the combobox finds a folder and Enter moves the files, ArrowRight opens a branch.
   - The terminal says that it has no drag and drop (`:drag-and-drop` is `NIL`); an agent drops a file on a folder all the same.
   - A failure path: an agent changes the combobox while it is disabled. `ui-act` signals `ui-not-actionable` with the reason `:disabled`; the restart `skip-action` lets the run go on.

7. **An agent edits a text field beside the person** ([`src/pair.lisp`](src/pair.lisp)).
   - Each step prints what the agent reads of the field (`:value`, `:caret`, `:selection`) and the screen.
   - The agent selects a word (`ui-act … :select-text`) and inserts in its place (`:insert-text`). One Ctrl+z of the person takes the whole insert back.
   - The person types a character after the agent has read the caret: the insert goes to the caret as it is then, and the character stays.
   - A failure path: a secret field tells no text, caret or length, and `:select-text` on it signals `ui-not-actionable`.
8. **A layout that changes with the width** ([`src/widths.lisp`](src/widths.lisp)).
   - One `constrained` container of ui-layout, drawn by the system `ui-backend-tui/layout`. The terminal reports the width of the container as a view fact, a subscription makes it a message, and the program picks its constraints: three columns, two, or one.
   - Six widths with the rectangles in cells and the screen.
   - A failure path: in 16 columns no layout holds. The last rectangles stay, and ui-layout's report names the constraints that are in each other's way.
   - The view facts, from which an agent or a test can solve the same layout.

9. **Two terminals on one run** ([`src/two.lisp`](src/two.lisp)).
   - Ada's terminal is the display of the run. Bo's is a view of it over ui-wire: a WebSocket on loopback, let in by a pairing code. Both run a tui-protocol loop; each step waits until the text stands on both screens.
   - Each has its own focus and caret. Ada writes in the field where Bo is typing, before his caret: his caret stays where he was, and he goes on.
   - The program gives terminals of the view class `:text` a tree of their own (another title).
   - Ada types a secret: Bo's terminal shows nothing of it, not its length either.
   - Bo leaves with Ctrl+q; the run goes on.
   - A failure path: a view with a wrong pairing code signals `wire-refused`.

10. **An agent asks, a person answers** ([`src/approval.lisp`](src/approval.lisp)).
    - The agent Bo runs a command that deletes a folder; ui-protocol/commands asks the person. The chosen answer is the only inverse one and has the mark `>`. Tab, Shift+Tab and the arrows move it.
    - After an answer the next question starts at `Do not run` again, also when it has the same words: an Enter too many never approves.
11. **An emoji of several code points is one character** in a field: a thumb with a skin tone, a family and a flag go with one Backspace each.

The demo drops the log-protocol records of the agent actions, since two runs take each step. [`ui-agent/`](../ui-agent/) prints them.

## On a real console

The system `ui-backend-tui/consoles` starts a child Lisp on a pseudo terminal (ConPTY on Windows, a pty on Linux), sends it the bytes of keys, mouse, paste and resize, reads its screen back through a terminal emulator and compares every cell with a twin that has no terminal. No window opens. The captured runs:

- [`consoles-windows.txt`](consoles-windows.txt): Windows 11, SBCL 2.6.11.
- [`consoles-linux.txt`](consoles-linux.txt): Ubuntu in WSL2, SBCL 2.5.2.

```bash
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require :asdf)' \
  --eval '(asdf:test-system :ui-backend-tui/consoles)'
```

**By hand**, the trip of section 9 in your own terminal. In Windows Terminal, in `harness\ui-tui`:

```powershell
cl-repo.cmd ros run --eval "(asdf:load-system :harness-demos-ui-tui)" --eval "(harness-demos-ui-tui:try)" --quit
```

The first screen may take a few minutes: `cl-repo` checks the packages, and the first run compiles them.

1. Type a place, press Tab, and type a name with an accent and an emoji (Win+. opens the emoji panel). The line at the bottom follows.
2. Press Backspace. The emoji goes as a whole and no half of it stays, also one with a skin tone, a family or a flag.
3. Make the window narrower and wider. The screen is drawn again without leftovers.
4. Click `[ Save ]` with the mouse. The number goes up by one.
5. Press Ctrl+q. The prompt is back, with what was on the screen before, and typing works.

## Not shown

- macOS: the console suite passes there in the CI of ui-backend-tui (arm64); this demo was not run there.
- The dialog, file chooser and menu overlays, and an alert of a program: the `windows` program opens and answers them inside its script, between the two captures.

## What the demo found

- In a horizontal row a `text` asks for the whole row, so a button after it is squeezed to one cell (the `todo` program's rows end in `[`): [ui-backend-tui#2](https://github.com/egao1980/ui-backend-tui/issues/2), fixed in 0.4.0.
- A key typed right after Tab, before the next frame, was lost in a text field: [ui-backend-tui#21](https://github.com/egao1980/ui-backend-tui/issues/21), fixed in 0.5.1.
