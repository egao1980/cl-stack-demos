# ui-backend-webview U1 demo: the gallery in real windows

`harness-demos-ui-webview` shows the ui-protocol gallery in real windows through **ui-backend-webview 0.1.0** (slice U1) and drives it as an agent would, by key path. It takes a screenshot of a window and then shows what happens on a machine with no WebView2 runtime. Brief: cl-stack [`docs/capabilities/ui.md`](https://github.com/egao1980/cl-stack/blob/main/docs/capabilities/ui.md), "U1 contract".

Every value printed comes from the run. The self-checks compare each window's tree with a headless run of the same program after every step, and the summary line counts the mismatches. [`demo-output.txt`](demo-output.txt) and [`screenshot.png`](screenshot.png) are from the last run: Windows 11, SBCL 2.6.11, with the published ui-backend-webview 0.1.0 and cl-stack-webview 0.12.0.1 (and ui-protocol 0.5.0), resolved by `cl-repo`.

![The form program in its window, filled in by the agent](screenshot.png)

## Run

It needs Windows with the WebView2 runtime (part of Windows 11), a desktop session, SBCL and `cl-repo`. A run takes about ten seconds. Windows open and close by themselves; leave them alone.

```bash
cd harness/ui-webview
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require :asdf)' \
  --eval '(asdf:load-system :harness-demos-ui-webview)' \
  --eval '(harness-demos-ui-webview:run-demo)' > demo-output.txt 2>&1
```

The forms use keywords, not strings, so the same line works through `cl-repo.cmd`. `run-demo` rewrites `screenshot.png`; `:screenshot` names another file. It returns true when no section stopped and no check failed.

## What each section shows

1. **The gallery in real windows.**
   - Each of the seven programs opens in a `:helper` window (the default mode: the window is its own process), and the form once more in an `:in-process` window. The demo waits until the window has loaded the page, then takes the program's `gallery-agent-script` with `ui-act`.
   - What an agent cannot do, such as a resize or a dropped file, is reported with `webview-inject`.
   - The first step of the counter clicks a disabled button. `ui-act` refuses it, and the demo takes the `skip-action` restart. That refusal is part of the script.
   - The windows program ignores `:close` on its main window, so its tree is still there after the last step. The demo closes the window.
   - The clock runs in real time here. The demo waits until it shows what the headless clock shows after the same number of virtual seconds.
2. **A screenshot.** `ui-capture` returns an image-protocol image of the whole window, which the demo encodes as a PNG. The size is in physical pixels, so it depends on the display's scale.
3. **No WebView2 runtime.**
   - `:runtime-directory` points at an empty directory. `run-ui` signals `webview-mode-unavailable` with reason `:runtime-missing` before any window opens. The transcript prints the report, with the directory's name replaced, and the restarts.
   - `use-browser` lets the run go on in `:browser` mode. With `:open nil` no browser starts, and the run still takes a click.

Every run is stopped on every exit, errors included: its window closes, its helper process ends and its server goes down.

## A mail program in the page (0.7.0)

A second system, `harness-demos-ui-webview/page`, shows a mail program with the wider vocabulary and uses it as a person does, in a headless Chrome or Edge. No window opens. The mouse, the keys and the drag come from the browser itself (DevTools protocol), not from script in the page.

[`page.mp4`](page.mp4) is the run as a video; the red dot stands for the pointer, which a headless browser does not draw. [`page-output.txt`](page-output.txt) has each step and the message the program got.

![Three mails are selected and the alert asks](page.png)

- **A modal alert.** Delete asks first. The alert has the focus, Escape keeps the mails and the focus goes back to the button.
- **Selection.** A click, then Shift and the arrows, in a list of 300 mails (400 in the program, 30 days shown) of which about 30 are in the page. Scrolling asks the program for the rows in view.
- **Drag and drop** of a mail onto a folder of the tree, and the tree by keys. One mail is still arriving: a rule of the program about `(:drop ID SOURCE POSITION)` refuses its drop.
- **What floats:** a context menu, a popover with a switch and a slider at its button.
- **A split** with a divider to drag, and **a combobox** that searches while you type.

```bash
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require :asdf)' \
  --eval '(asdf:load-system :harness-demos-ui-webview/page)' \
  --eval '(harness-demos-ui-webview/page:run-demo)' > page-output.txt 2>&1
bash record-page.sh    # makes page.mp4; needs ffmpeg, about a minute
```

## An agent beside the person, and a layout by width (0.8.0)

The same system has a second program, a letter, in the same headless browser. [`editing.mp4`](editing.mp4) is the run as a video, [`editing-output.txt`](editing-output.txt) has each step with what the agent reads and does.

![A letter that a person and an agent write](editing.png)

- **The caret.** The agent reads where the person's caret is and inserts a name there. One Ctrl+Z by the person takes it back.
- **No letter is lost.** The person types on after the agent has read the field. The insert goes behind what is there now.
- **A selection.** The agent selects a letter, the person types over it.
- **Both at once.** The person fills in one field while the agent goes on in the other. The focus stays with the person.
- **A secret field.** The agent is told no text, no caret and no length. It is told that it can insert.
- **The layout** is ui-layout's `constrained` container (`ui-backend-webview/layout`). The program hears of the container's width and puts the facts beside the letter or below it. The typed PIN stays: nothing is drawn again.

```bash
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require :asdf)' \
  --eval '(asdf:load-system :harness-demos-ui-webview/page)' \
  --eval '(harness-demos-ui-webview/page:run-editing)' > editing-output.txt 2>&1
bash record-page.sh editing    # makes editing.mp4
```

## Charts, light and dark (0.9.0)

The third program shows charts as canvas-backend-svg draws them, in the same headless browser. [`charts.mp4`](charts.mp4) is the run as a video, [`charts-output.txt`](charts-output.txt) has the steps. Until 0.9.0 the page had an empty place where a chart belongs.

![One chart of each kind, in the dark](charts.png)

- **The options** that a backend has to name in `:charts` of `backend-capabilities`: a value at each bar, a line at each tick, horizontal bars.
- **New numbers** reach the picture as any other change does.
- **A name an agent sends** is a text in the page, also when it looks like markup.
- **Dark:** the charts follow the system as the rest of the page does. No chart is drawn again for it.
- **One chart of each kind.** At each step the demo checks that no text reaches over the edge of its chart.
- **What cannot be drawn is refused.** The same program with a chart backend that has no horizontal bars: `ui-unsupported-node`, and the restart `use-placeholder` puts a text in the place.

```bash
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require :asdf)' \
  --eval '(asdf:load-system :harness-demos-ui-webview/page)' \
  --eval '(harness-demos-ui-webview/page:run-charts)' > charts-output.txt 2>&1
bash record-page.sh charts    # makes charts.mp4
```

## A drawing that follows a slider (0.10.0)

The fourth program shows a `drawing-view`: a room, and where the sun falls at an hour of the day. The program makes a canvas-protocol draw list from the hour and the angle of the desk, and canvas-backend-svg puts it into the page as SVG. [`drawings.mp4`](drawings.mp4) is the run as a video, [`drawings-output.txt`](drawings-output.txt) has the steps. Until 0.10.0 the page had an empty box where a drawing belongs.

![The room at two in the afternoon, with the desk turned](drawings.png)

- **What is drawn:** gradients, a clip, shadows and blur, turned and moved groups, dashes, texts, paths.
- **A slider moves the light.** Each key press makes a new draw list. The slider keeps the focus, because only the drawing is sent.
- **A name an agent sends** is a text in the picture, also when it looks like markup.
- **In less room** the drawing is cut, not made smaller.
- **Dark:** the page follows the system. A draw list has its own colours, so a program that wants others in the dark draws another list.
- **What cannot be drawn is said.** Where no library draws, `ui-unsupported-node` has the restart `use-placeholder`. A list with an operation that is none is a `ui-backend-error`, and `continue` keeps the picture before it.

The pointer and the keys do not reach a drawing in the page yet ([ui-backend-webview#47](https://github.com/egao1980/ui-backend-webview/issues/47)), so the program is used through its sliders.

```bash
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require :asdf)' \
  --eval '(asdf:load-system :harness-demos-ui-webview/page)' \
  --eval '(harness-demos-ui-webview/page:run-drawings)' > drawings-output.txt 2>&1
bash record-page.sh drawings    # makes drawings.mp4
```
