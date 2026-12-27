# ui-layout demo: layout constraints for ui-protocol

`harness-demos-ui-layout` runs **ui-layout 0.7.1** (slice UY, [cl-stack#1134](https://github.com/egao1980/cl-stack/issues/1134)) from GHCR. A layout is written as constraints, handed to optimize-protocol as data, and solved: exactly on optimize-backend-cassowary and optimize-backend-qp, in doubles on optimize-backend-osqp. Sections 7, 8 and 10 use it in headless ui-protocol runs, section 9 lays out a tree of boxes with no run, section 11 puts ui-wire between the run and its views. Everything runs in one process, with no network and no display. Brief: cl-stack [`docs/capabilities/ui.md`](https://github.com/egao1980/cl-stack/blob/main/docs/capabilities/ui.md), "UY contract", "Layout rules contract" and "Layout for a view behind a wire".

Every value printed comes from the run. The self-checks compare it with what the constraints give when worked out by hand, and the summary line counts the mismatches. The code is in [`src/demo.lisp`](src/demo.lisp). [`demo-output.txt`](demo-output.txt) is the output of the last run, from the version line on: Windows, SBCL 2.6.11, ui-layout 0.7.1 on ui-protocol 0.28.0, ui-wire 0.14.0, optimize-protocol 0.13.0, and the backends cassowary 0.2.0, qp 0.1.0 and osqp 0.1.1.

## Run

```bash
cd harness/ui-layout
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require :asdf)' \
  --eval '(asdf:load-system :harness-demos-ui-layout)' \
  --eval '(uiop:quit (if (harness-demos-ui-layout:run-demos) 0 1))' > demo-output.txt 2>&1
```

It needs SBCL and `cl-repo`. The OSQP library comes with the cl-stack-osqp package. The forms use keywords, not strings, so the same line works through `cl-repo.cmd` on Windows. The exit status is 1 when a self-check fails or a section stops on an error.

The output has no timings and is meant to be the same on every run. OSQP's own digits can differ between machines, so section 6 prints what does not depend on them: the rectangles on the pixel grid, whether the answer was accepted, and the judgement. The accuracy in the judgement is the one the backend was made with, 1e-6.

## What each section shows

Symbols are printed by name, in lower case and without a package. A rectangle is left, top, width and height, relative to the container.

1. **A layout is data, and so is its problem.** Three panels: `row` with a gap of 8, equal tops and bottoms from `align`, a required minimum for the editor and one for the navigation, `equal-sides` at `:medium`, `nav-wide` at `:weak`. `layout-constraints` gives them back as written; `layout-problem` is the plist `optimize-protocol:make-problem` takes, with variables such as `nav.width`, and optimize-protocol solves it as it is.
2. **Solved exactly.** Cassowary, the default backend, answers in rationals. The window narrows from 1000 to 576: at 801 `nav-wide` has given way and both sides are 385/2 wide, at 700 `equal-sides` has given way too, and the editor never goes below its 400. `pixel-rectangles` puts the edges of the 801 layout on the grid and the gaps stay 8.
3. **Content sizes.** A dialog whose nodes have natural, minimum and maximum sizes. A natural size becomes two rows, resisting at `:strong` and hugging at `:weak`, so a `:medium` wish stretches a button and cannot squeeze one. A required `:max-width` can.
4. **An impossible layout.** At 560 wide `solve-layout` signals `layout-infeasible`. Its report names the eight constraints that cannot hold together, as text and as data.
   - `continue` returns a result with the status `:infeasible`, the report and no rectangles.
   - `remove-constraints` drops the ones named. `equal-sides` is not in the core, so dropping it does not help and the condition is signalled again; dropping `nav-min` does.
   - `use-value` solves another layout, made with `layout-with`.
   - `check-layout` is the lint: NIL at 576, the report at 575. A misspelt child is refused earlier, by `layout-syntax-error`.
5. **A session.** `layout-resize`, a divider dragged with `layout-suggest` (a wish at `:strong`, so the required `nav-min` stops it), and `update-layout` with the rectangles that moved, two of three when the window grows. A window of 500 cannot hold: the condition is signalled, the last rectangles stay, and the session works again at 800. A constraint is added and removed by name; the same name twice is refused.
6. **Squared wishes.** Three columns wish for 600 in a width of 480. With `:violation :squared` each loses 40.
   - Cassowary refuses the squared level with `optimize-unsupported`; the QP backend solves it exactly.
   - OSQP's answer is not exact. `layout-criteria` says what is good enough for the pixel grid, an accuracy of 1/960 of the container; the answer is accepted, `explain-judgement` says why, and on the pixel grid it equals the exact one.
   - For a grid of 1/100000 the same answer is refused as `:coarse`. `optimize-not-accepted` is signalled, and the restart `use-backend` takes the exact backend's answer instead.
7. **In a headless ui-protocol run.** The gallery's `:workbench` program (`ui-layout/gallery`) has a `constrained` node.
   - `ui-tree-text` is what an agent sees: a group whose children have key paths.
   - The display reports the container's size as view facts (`layout-fact-name`), and `headless-rectangles` solves the run's layouts. A narrower window is a new fact and new rectangles, with no message to the program.
   - An agent moves the slider and hides the side panel through `ui-act`; the view gives other constraints and the rectangles follow. A maximum width is a fact on the child's path.
   - At 300 wide the run signals `layout-infeasible` with the report.

8. **The gallery by its shared names.** `ui-layout/gallery` has the names of `ui-protocol/gallery` (`gallery-names`, `gallery-program`, `gallery-script`, `gallery-checks`, `gallery-agent-script`), so a host that plays one plays the other.
   - An agent plays `:workbench` and `:dialog` through `ui-act`; the steps `:view-fact` are what the display reports.
   - The checks hold: props, children, rectangles, and for `:dialog`, which ends too narrow, the ids of the constraints that cannot hold together.
9. **The window's edge under the pointer.** `make-layout-tree` lays out a log of 24 lines on a backend that counts what it is asked. Four new widths move 73 rectangles each and ask the solver nothing, because the tree knows how its answers move with the width. At 240 the texts wrap, and that is solved. Every width is compared with a tree made afresh.
10. **Panes arranged by rules** ([`src/rules.lisp`](src/rules.lisp)). A mail program with folders, a list and a letter. Its view has one `constrained` node with one element made by `layout-rules`: three classes of width, nine rules and six named sets of constraints.
   - The window narrows from 1100 to 400: three columns, then folders as icons, then one pane over a bar. When a letter is opened the program states a fact, and the letter takes the place of the list.
   - An edge that trembles on the breakpoint 560 changes the panes once, because the class is entered 24 later than it is left.
   - `layout-why-text` says which rule and facts a constraint rests on, and where a rule that does not apply fails.
   - The person pins the folders at 220 in a window of 640. That cannot hold, and the report names the rule and the fact of the pin beside those of the arrangement.
   - An agent reads the rules as data with `ui-node-props`, adds a rule and a set, and sends them with `agent-change-constraints`. A rule that sets the width it reads is refused, and so is any change in a program without a method for `layout-change-message`.

11. **Two views behind a wire** ([`src/views.lisp`](src/views.lisp)). One run shows a walk: its stops, a map and a text that wraps. A desktop of 900 and a phone of 360 follow it over ui-wire. They have no solver: they report sizes as the wire's facts, and `make-view-layouts` answers each with its own rectangles, by the same constraints and rules. The rectangles come in the message `layout` of wire 1.3; `layout-endpoint` is all the code that joins ui-layout and ui-wire.
   - The phone narrows to 240. The first round trip gives the widths, the second the height the text needs at its new width. Neither is a commit of the run.
   - The desktop crosses the breakpoint 560, and only its panes go below each other.
   - A third view speaks wire 1.2. It reports its sizes too, is told nothing and shows a stack.
   - The phone loses its link, and its window changes meanwhile. It keeps what it had, and when it is back it is told everything.
   - The phone reads nothing while its window goes through 100 widths. It gets the first layout and the newest, not the 98 between.
   - The phone lies about its sizes. It keeps its last rectangles, the report says why, the run logs it once, and the desktop hears nothing.

## What a resize costs over the wire

`harness-demos-ui-layout/measure` ([`src/measure.lisp`](src/measure.lisp)) puts the walk of section 11 behind a WebSocket on loopback, both ends in one process, and measures at the view: from the moment it says a new width until it has the rectangles. A time is added to each round trip. The view polls without a pause, and the added time stands on the way down.

```bash
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require :asdf)' \
  --eval '(asdf:load-system :harness-demos-ui-layout/measure)' \
  --eval '(harness-demos-ui-layout/measure:measure-resizes)'
```

[`measure-output.txt`](measure-output.txt), Windows 11, SBCL 2.6.11, ui-wire 0.13.0, other work on the machine, in milliseconds:

| Added to a round trip | A new width to its rectangles (200 runs) | The height that follows it (200 runs) | The last width of a drag (20 drags) |
|---|---|---|---|
| 0 | 0.38, 95% 0.47 | 0.69, 95% 0.85 | 0.70, longest 1.03 |
| 30 | 30.8, 95% 31.2 | 31.2, 95% 31.6 | 49.9, longest 60.4 |
| 100 | 100.9, 95% 101.2 | 101.3, 95% 101.8 | 155.5, longest 202.4 |

The first number is the median. A drag is 91 to 110 widths, one each 16 ms. Its last width can wait for two round trips: one for the layout that is under way, one for its own. Not measured: a real network, a browser, Flutter.

## The videos

[`rules.mp4`](rules.mp4) shows the program of section 10 for 32 seconds: the panes are the rectangles of the run, and below the window stand the rules that apply. `./record-rules.sh` makes it: [`src/film.lisp`](src/film.lisp) draws each step as SVG, a headless Chrome or Edge takes the picture, ffmpeg joins them. No window opens. `SBCL` names the program when `sbcl` is not on `PATH`.

[`views.mp4`](views.mp4) shows the two views of section 11. The link is slow on purpose, so that the time between a resize and its answers can be seen: the panes stay where they were, clipped to the window. Then the phone loses its link and comes back. At the end the link is quick. The texts at the bottom are the messages as they went over the wire. `./record-views.sh` makes it from [`src/film-views.lisp`](src/film-views.lisp), in the same way.

No step was worked around.
