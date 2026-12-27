# ui-rendered demo: one program, two hosts

`harness-demos-ui-rendered` runs **ui-backend-rendered 0.1.0**, the drawn widgets of [ui-protocol](https://github.com/egao1980/ui-protocol) without a window, on two hosts:

- **svg-host**, the demo's own ([`src/host.lisp`](src/host.lisp), 27 lines): it writes the window as SVG with [canvas-backend-svg](https://github.com/egao1980/canvas-backend-svg). It has no cursor, no clipboard and no input method.
- **[ui-backend-impeller](https://github.com/egao1980/ui-backend-impeller) 0.5.0**: the same core in an SDL3 window drawn with Impeller.

![The same program drawn by both hosts](pictures.png)

Left is the SVG as a browser shows it, right the picture read back from the Impeller window. Both come after the script of the gallery. The places differ a little: svg-host measures text with canvas-protocol's fixed measurer, Impeller with the fonts it draws.

It is slice UIR of the self-drawn backend ([cl-stack#1214](https://github.com/egao1980/cl-stack/issues/1214)). How to write a host is in the [README of ui-backend-rendered](https://github.com/egao1980/ui-backend-rendered#write-a-host).

## What it does

1. Starts the gallery's `:vocabulary` on both hosts and compares the mounted nodes.
2. Runs the gallery's own script on both, step by step. After each step the nodes are compared again, and svg-host says whether its picture changed and how often it was asked to draw.
3. Writes both pictures and a page that shows them side by side.

[`demo-output.txt`](demo-output.txt) is the last capture. Its last line counts the checks that failed. The log lines that ui-protocol writes for each action, with the time, are left out of it.

## Run

It needs what ui-backend-impeller needs: Windows, macOS or Linux with a desktop session and OpenGL ES 3 or Metal. It was run on Windows x86-64. The window stays hidden. In PowerShell, with `sbcl` and `cl-repo` on the path:

```powershell
cd harness\ui-rendered
cl-repo.cmd run -- sbcl --noinform --non-interactive --no-userinit --eval "(require :asdf)" --eval "(let ((*standard-output* (make-broadcast-stream))) (asdf:load-system :harness-demos-ui-rendered))" --eval "(harness-demos-ui-rendered:main)" > demo-output.txt 2>&1
```

The run writes `impeller.png` and `page.html` here (not committed). `pictures.png` is that page in a headless Edge or Chrome:

```powershell
msedge --headless=new --disable-gpu --hide-scrollbars --window-size=1328,630 --user-data-dir="$env:TEMP\ui-rendered-edge" --screenshot="$PWD\pictures.png" "file:///$PWD/page.html"
```

There is no video: nothing moves between the two pictures.
