# ui-theme demo: one token, a page and a drawing

`harness-demos-ui-theme` runs [theme-protocol](https://github.com/egao1980/theme-protocol) 0.1.0. It derives a theme from the default one, changes the token `:accent`, and shows the same four widgets as

- a canvas page, styled by [canvas-protocol](https://github.com/egao1980/canvas-protocol)'s `canvas.css`,
- a drawing by [ui-backend-rendered](https://github.com/egao1980/ui-backend-rendered), written as SVG.

![Four widgets in the default theme and in the derived one, as a page and drawn](pictures.png)

```lisp
(theme:derive-theme theme:*default-theme*
                    :name :plum
                    :tokens (list (theme:make-theme-token
                                   :accent :color
                                   (theme:parse-theme-color "#8e3b8a")      ; light
                                   (theme:parse-theme-color "#e2a6de"))))   ; dark
```

## What it does

1. Asks the widget table (`widget-theme`) for the component, variant and states of each widget, and `component-style` whether it takes the accent.
2. Prints what is new in `canvas.css`: two declarations, light and dark.
3. Prints what is new in the draw list: one colour, the page's.
4. Sends the theme as JSON to another end and back: the same `canvas.css`, the same drawing.

[`demo-output.txt`](demo-output.txt) is the last capture. Its last line counts the checks that failed. The sizes in the picture differ because the demo gives the drawn widgets fixed rectangles, while the page lays its own out.

## Run

It needs no window and no GPU. In PowerShell, with `sbcl` and `cl-repo` on the path:

```powershell
cd harness\ui-theme
cl-repo.cmd run -- sbcl --noinform --non-interactive --no-userinit --eval "(require :asdf)" --eval "(let ((*standard-output* (make-broadcast-stream))) (asdf:load-system :harness-demos-ui-theme))" --eval "(harness-demos-ui-theme:main)" > demo-output.txt 2>&1
```

The run writes `page.html` with its two frames here (not committed). `pictures.png` is that page in a headless Edge or Chrome:

```powershell
msedge --headless=new --disable-gpu --hide-scrollbars --force-prefers-color-scheme=light --window-size=760,400 --user-data-dir="$env:TEMP\ui-theme-edge" --screenshot="$PWD\pictures.png" "file:///$PWD/page.html"
```

There is no video: nothing moves.
