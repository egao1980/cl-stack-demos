# ui-miser: one small program on Miser and on SBCL

A chart, a text that changes and a button ([`src/energy.lisp`](src/energy.lisp)), written with [ui-protocol](https://github.com/egao1980/ui-protocol). It runs three ways: with no display, as a page of ui-backend-webview in a headless browser, and in a hidden window that ui-backend-impeller draws. The sizes are a phone's (390 by 844) and a tablet's (820 by 1180).

The question behind it ([cl-stack#1435](https://github.com/egao1980/cl-stack/issues/1435)): can such a program run on the [Miser](https://github.com/coalton-lang/miser) Lisp? Checked on 2026-12-27 on Windows x86-64 with the published packages:

| | SBCL 2.6.11 | Miser (egao1980/miser `cl-stack` 0c6f58a) |
|---|---|---|
| No display | yes | yes, the same texts |
| Page | yes | the page appears, the button does nothing: [rpc-backend-htmx#50](https://github.com/egao1980/rpc-backend-htmx/issues/50) |
| Window | yes | no backend can be made: [ui-backend-impeller#25](https://github.com/egao1980/ui-backend-impeller/issues/25), then [cl-stack-unicode#5](https://github.com/egao1980/cl-stack-unicode/issues/5) |

[`demo.mp4`](demo.mp4) (11 seconds) is SBCL: left the page at phone size, right the window at tablet size, after the same presses. [`demo-output.txt`](demo-output.txt) has the output of both Lisps.

## The program with no display, as one file

Medians of 7 runs, the programs in turn. `start` is from the start of the process to the first text, `step` is one press with its new tree, over 1000 presses.

| | File | Start | Step | Memory after the start | Most memory |
|---|---|---|---|---|---|
| SBCL, not compressed | 71.3 MB | 114 ms | 0.095 ms | 104 MB | 132 MB |
| Miser, level 0 | 34.9 MB | 62 ms | 1.64 ms | 18 MB | 22 MB |
| Miser, level 1 | 31.1 MB | 59 ms | 1.55 ms | 14 MB | 17 MB |
| Miser, level 2 | 28.4 MB | 58 ms | 1.61 ms | 14 MB | 17 MB |
| Miser, level 3 | 8.8 MB | 56 ms | 1.64 ms | 12 MB | 14 MB |
| Miser, level 4 | 8.8 MB | 60 ms | 1.62 ms | 12 MB | 15 MB |

The machine was in use. No chart is drawn here, and nothing is said about a page or a window.

## Run

Windows x86-64 with a GPU driver that has OpenGL ES 3, and Chrome or Edge. `sbcl`, `cl-repo` and, for the film, `ffmpeg` are on the path (Roswell keeps its SBCL in `~\.roswell\impls\x86-64\windows\sbcl-bin\<version>\bin`). No window appears. In this folder:

```powershell
New-Item -ItemType Directory -Force pictures
cl-repo.cmd run -- sbcl --noinform --non-interactive --no-userinit --eval "(require :asdf)" --eval "(asdf:load-system :harness-demos-ui-miser/web)" --eval "(asdf:load-system :harness-demos-ui-miser/window)" --eval "(print (harness-demos-ui-miser:run-headless))" --eval "(print (harness-demos-ui-miser/web:run-web :presses 17))" --eval "(print (harness-demos-ui-miser/window:run-window :presses 17))"
pwsh -File film.ps1 -Pictures pictures
```

The numbers printed are the milliseconds from each press to the new text. This repository's CI does not run this demo.
