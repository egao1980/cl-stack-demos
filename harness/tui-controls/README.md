# TUI demo: control characters never reach the terminal

`harness-demos-tui-controls` runs **tui-protocol 0.4.0** from GHCR ([tui-protocol#4](https://github.com/egao1980/tui-protocol/issues/4)). A hostile string (tab, `ESC [31m`, CR, BS, NEL U+0085, DEL, CSI U+009B `2J`, BEL) is drawn on a canvas, rendered, and fed to the pure-Lisp terminal emulator (`terminal-backend-lisp`). The same text written raw shows what 0.3.0 sent.

Everything is in [`src/demo.lisp`](src/demo.lisp). [`demo-output.txt`](demo-output.txt) is the output of the last run, on macOS arm64 with SBCL 2.6.11, home paths replaced by `~`.

## Run

```bash
cd harness/tui-controls
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-tui-controls")' \
  --eval '(harness-demos-tui-controls:run-demos)' > demo-output.txt 2>&1
```

No network after install; under a second. `run-demos` returns `NIL` when one of its 17 checks fails or a section stops on an error.

## What each section shows

1. **Before.** The text written raw to a 40×2 emulator: the SGR turns 10 cells red, CR and BS move the cursor back, and the screen no longer shows what the app drew.
2. **After.** `draw-text` expands the tab to column 8 and shows every other control as U+FFFD. `render-full` sends no control byte from the text; the emulator's screen equals the canvas cell for cell, and no cell is red.
3. **One control at a time.** Tab, BS, CR, ESC, DEL, NEL, CSI: class, action (`control-char-action`), and screen = canvas for each.
4. **Tab stops.** `:tab-width 4`, stops counted from each canvas's left edge (a sub-canvas too). The #4 repro: a tab row, then a blank frame by `render-diff` leaves no stale cells.
5. **Hyperlink targets.** An OSC 8 target carrying `ESC \ ESC [2J BEL` goes out with U+FFFD in their place: it can't close the link early or clear the screen.
6. **The policy.** `*control-char-policy*` (policy-protocol) decides each class; `policy-explain` says why ESC is replaced. Failure path: `make-canvas :tab-width 0` signals a `type-error`; the `store-value` restart supplies 4.

## Issues found

None.
