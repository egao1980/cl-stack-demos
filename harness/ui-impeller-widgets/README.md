# ui-impeller-widgets demo: a whole UI drawn by Impeller, for a person and an agent

`harness-demos-ui-impeller-widgets` runs **ui-backend-impeller 0.1.0**, the [ui-protocol](https://github.com/egao1980/ui-protocol) backend that draws every widget itself in an SDL3 window. It is slice UI3 of the self-drawn backend ([cl-stack#1238](https://github.com/egao1980/cl-stack/issues/1238)), on top of what [`ui-impeller-frame`](../ui-impeller-frame/) and [`ui-impeller-canvas`](../ui-impeller-canvas/) show. Contract: cl-stack [`docs/capabilities/ui.md`](https://github.com/egao1980/cl-stack/blob/main/docs/capabilities/ui.md), "UI3 contract". The demo uses exported API only.

[`demo.mp4`](demo.mp4) is the video. [`demo-output.txt`](demo-output.txt) is the last capture; every value in it comes from the run, and its last line counts the self-checks that failed. It holds no times and no paths. [`frame.png`](frame.png) is the last picture the agent took in that run. This repository's CI does not run this demo; it is run by hand.

## What it needs

- Windows x86-64: the only overlay of cl-stack-sdl3 and cl-stack-impeller so far.
- A GPU driver with an OpenGL ES 3 profile, and a desktop session.
- `sbcl` and `cl-repo` on the path (Roswell keeps its SBCL in `~\.roswell\impls\x86-64\windows\sbcl-bin\<version>\bin`). The video also needs `ffmpeg`.

Every window is hidden: nothing appears on the desktop, the focus stays where it is and the clipboard is not used. The fonts are the system's.

## Run

In PowerShell:

```powershell
cd harness\ui-impeller-widgets
cl-repo.cmd run -- sbcl --noinform --non-interactive --no-userinit --eval "(require :asdf)" --eval "(let ((*standard-output* (make-broadcast-stream))) (asdf:load-system :harness-demos-ui-impeller-widgets))" --eval "(harness-demos-ui-impeller-widgets:main)" > demo-output.txt 2>&1
```

`main` returns normally when every check held and signals an error otherwise, so the exit code is 0 or 1. The run also writes `frame.png` in this folder again. Widths and scroll offsets depend on the system's fonts.

## What each section shows

1. **The gallery, unchanged.** Eight programs of `ui-protocol/gallery` with the scripts and checks every backend runs, in a light and in a dark window. The checks read the mounted nodes with `ui-node-props`. Two checks of `:windows` need a tray icon, which this backend refuses; the refusal is answered with `use-placeholder`.
2. **Three of them with a pointer.** A tooltip, Escape on a popover, the wheel, a slider, a switch; rows selected with Ctrl, a lazy tree item, a file dragged to a folder; a menu and a modal dialog.
3. **The floor plan: ui-layout's tree layout.** A hall is a tree of `ui-layout:box`es ([`src/plan.lisp`](src/plan.lisp)): two rows of bays as wide as each other, an aisle between them. `make-layout-tree` with `:grid 1/2` and `update-layout-tree` give the rectangles on whole pixels; a wider hall answers what moved; a hall that is too narrow is `layout-tree-infeasible` with the path of the box, and after `continue` the tree keeps its last rectangles. The application paints these rectangles into the image it shows, and the demo looks for a bay's colour in the window.
4. **The depot, used by a person.** The demo's own application, an ordinary ui-protocol program ([`src/depot.lisp`](src/depot.lisp)): a tree and the plan on the left, a table and a parcel's details on the right, a popover with a slider and a switch, a dialog, a progress bar. A click on a row changes the details, the plan and a button. The divider is dragged, and the details turn from a card into one line. Then keys alone: Tab, an arrow, Space, Enter.
5. **The same window, used by an agent** on another thread ([`src/agent.lisp`](src/agent.lisp)). It reads `ui-tree`, finds the button with `ui-find`, selects and presses with `ui-act`, waits for the dialog and for the van with `ui-wait-for`, and takes pictures with `ui-capture`. It says what it does in the line at the foot of the window. The carrier key is a secret: `:redacted` in the tree and in the props, marks in the picture, and the picture stays the same with a key of another length. A policy forbids one button; the agent gets `ui-not-actionable` with the reason `:denied`.
6. **Node props and node facts** (ui-protocol 0.10.0, "Props of one node" and "Facts about nodes" in its README). `ui-node-props` of the progress bar and of the secret field. The backend reports how wide the right pane is, `(:node-fact :display "main/panes/work" :width 618)`; the `choose` in the view asks for 520 or more, and `ui-choices` names the fact its answer stands on.
7. **Under `run-ui`.** Sections 1 to 6 make the turns of the loop themselves, so that the film gets a frame for every step. Here the program runs as in any application: `run-ui` on a thread of its own, an action from another, no frame while nothing changes, and nothing native left after `ui-stop`.

A person's input is given with `ui-backend-rendered:rendered-input`, the same events the window makes from SDL's: pointer, wheel and keys ([`src/stage.lisp`](src/stage.lisp)).

**No typing.** Text fields show their value, the focus and the marks of a secret, but the backend has no text input yet. It comes with the next slice (UI4), so the demo types nothing.

## The video

[`demo.mp4`](demo.mp4) is 39 seconds, 1200 by 800 at 30 frames per second. It is made of sections 2, 4 and 5, with the same checks.

| From | What |
|------|------|
| 0:00 | gallery `:vocabulary`, light: tooltip, wheel, slider with the progress bar, switch |
| 0:06 | gallery `:selection`, dark: Ctrl selection, a lazy item, a file dropped on Archive |
| 0:10 | gallery `:windows`, dark: menu and dialog |
| 0:13 | the depot and a person: row, wheel, divider, tree, filter, then keys with their focus ring, dialog |
| 0:28 | the depot and an agent: read the line at the foot of the window |

Each frame is read back from the hidden window with `ui-capture` in the backend's `:frame-hook` and piped to `ffmpeg`: no screen capture and no file in between. The pointer is drawn into the frames afterwards; it turns blue while its button is down. The agent has no pointer. In this folder:

```powershell
cl-repo.cmd run -- sbcl --noinform --non-interactive --no-userinit --eval "(require :asdf)" --eval "(asdf:load-system :harness-demos-ui-impeller-widgets)" --eval "(harness-demos-ui-impeller-widgets:record)"
```

The frames are as large as the window is in pixels, 1920 by 1280 on a display at 200 percent, and `ffmpeg` scales them.

## Known limits

- **A layout chosen by a node's width can be one commit late** (ui-protocol 0.12.0). The backend reports the width of a pane after each commit. When that report falls into the batch that made the commit, the fact is stored but the `choose` is not decided again until the next commit. While the divider is dragged every move is a commit, so it does not show. In a program where a single action changes the width, the old layout can stay until something else changes. For the same reason the details are in the view from the start, also with no parcel picked.
- **The first click beside an open popover only closes it.** This is how `:dismiss :any` works here.
