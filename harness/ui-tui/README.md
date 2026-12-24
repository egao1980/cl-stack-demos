# ui-backend-tui demo: the gallery in a terminal

`harness-demos-ui-tui` runs **ui-backend-tui 0.1.0**, the ui-protocol backend that draws the node tree in terminal cells through tui-protocol. The same `ui-init` / `ui-update` / `ui-view` program that opens a window on the webview or IUP backends runs in a terminal. Brief: cl-stack [`docs/capabilities/ui.md`](https://github.com/egao1980/cl-stack/blob/main/docs/capabilities/ui.md), "Terminal backend rules (U6)" and "Agent access".

Every value printed comes from the run. The self-checks compare it with what the brief says, and the summary line counts the mismatches. [`demo-output.txt`](demo-output.txt) is the output of the last run. After the `cl-repo` and SBCL banner, its first lines say where the systems came from, their versions and on which system it ran: the last capture is from the published packages on Windows 11, with ui-protocol 0.5.0 and tui-protocol 0.4.0. This repository's CI does not run the harness demos; the demo is run by hand.

**No console is used.** Every screen in the output is a text capture of an in-memory terminal, so the demo runs the same on any OS and under a redirect. It was never run on a real console: see "Not shown" below.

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

## What each section shows

1. **The gallery in a terminal, with text captures.**
   - Every program of `ui-protocol/gallery` is mounted on a `ui-tui-backend` (72 x 20 cells, virtual clock) with no loop: the caller's thread steps the run.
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

The demo drops the log-protocol records of the agent actions, since two runs take each step. [`ui-agent/`](../ui-agent/) prints them.

## Not shown

- A real console. To run a program in one, load `tui-backend-tty` and pass its terminal: `(ui:run-ui program :backend (ui-backend-tui:make-ui-tui-backend :terminal (tui-backend-tty:make-tty-backend)))`. That path is tested only on a scripted terminal in the backend's own tests; nobody has run it on a Linux or macOS terminal or a Windows console yet.
- The dialog, alert, file chooser and menu overlays: the `windows` program opens and answers them inside its script, between the two captures.

## What the demo found

- In a horizontal row a `text` asks for the whole row, so a button after it is squeezed to one cell (the `todo` program's rows end in `[`): [ui-backend-tui#2](https://github.com/egao1980/ui-backend-tui/issues/2).
