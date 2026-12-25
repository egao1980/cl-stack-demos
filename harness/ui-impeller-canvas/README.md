# ui-impeller-canvas demo: canvas-protocol draw lists drawn by Impeller

`harness-demos-ui-impeller-canvas` runs **canvas-backend-impeller 0.1.0**: it draws canvas-protocol 0.12.0 draw lists with Impeller, measures text on the same paragraphs it draws, and reads the pictures back. It is slice UI2 of the self-drawn UI backend ([cl-stack#1237](https://github.com/egao1980/cl-stack/issues/1237)). Contract: cl-stack [`docs/capabilities/ui.md`](https://github.com/egao1980/cl-stack/blob/main/docs/capabilities/ui.md), "UI2 contract". The demo uses exported API only.

Every value printed comes from the run, and the summary line counts the self-checks that failed. [`demo-output.txt`](demo-output.txt) is the last capture; its first lines say how it was made and where the systems came from. It holds no times and no addresses, so two runs on one machine print the same. [`frame.png`](frame.png) is the picture that run read back. This repository's CI does not run this demo; it is run by hand.

## What it needs

- Windows x86-64: the only overlay of cl-stack-sdl3 and cl-stack-impeller so far.
- A GPU driver with an OpenGL ES 3 profile, and a desktop session.
- `sbcl` and `cl-repo` on the path (Roswell keeps its SBCL in `~\.roswell\impls\x86-64\windows\sbcl-bin\<version>\bin`). The video also needs `ffmpeg`.

The window is hidden, so nothing appears on the desktop. The fonts are the system's.

## Run

In PowerShell:

```powershell
cd harness\ui-impeller-canvas
cl-repo.cmd run -- sbcl --noinform --non-interactive --no-userinit --eval "(require :asdf)" --eval "(let ((*standard-output* (make-broadcast-stream))) (asdf:load-system :harness-demos-ui-impeller-canvas))" --eval "(harness-demos-ui-impeller-canvas:main)" > demo-output.txt 2>&1
```

`main` returns normally when every check held and signals an error otherwise, so the exit code is 0 or 1. The run also writes `frame.png` in this folder again. The text widths and the ink depend on the fonts of the system.

## What each section shows

1. **The renderer.** The versions, the features the renderer says it cannot draw, what its measurer can do, and what it holds before anything is drawn.
2. **Text measured.** Width, height and lines of a wrapped text; the boxes around an emoji above U+FFFF, which is one string index and two UTF-16 units; a hit test; a word range; the first character of an Arabic text at its right end.
3. **A draw list is data.** The list printed, then four of its pixels. The array is premultiplied; the image-protocol image has straight alpha.
4. **A refusal.** A dashed rounded rect signals `canvas:unsupported-draw-operation`. The same picture is then drawn twice, answered with `canvas:skip-operation` and with `canvas:use-placeholder`; what was drawn is printed each time.
5. **Conformance.** `canvas:run-draw-conformance` and `canvas:run-measurer-conformance` through this renderer, with their failure counts.
6. **The picture.** The eight scenes of the video put together into one draw list, drawn at two pixels a unit and written as `frame.png` with image-protocol and image-backend-lisp. Then what the renderer holds.
7. **Released.** What it holds after its release, and the condition when it is used again.

## The video

[`demo.mp4`](demo.mp4) is 32 seconds, 800 by 600 at 30 frames per second: eight scenes of four seconds, each frame one draw list that depends on the frame's number only.

1. **Shapes**: rect, rounded rect, oval; line caps, dashes, joins.
2. **Paths**: a cubic and a quadratic curve with their control points, an arc, a star under both fill rules.
3. **Clips**: a rect, a rounded rect, a turning path, the intersection of two.
4. **Gradients, shadow and blur**: linear and radial gradients that move, a shadow, a blurred path, a gradient on a stroke.
5. **Layers and images**: three ovals translucent one by one and as one layer; an image made in Lisp, a part of it by source rectangle, one with alpha.
6. **Text and its measured boxes**: Latin, Cyrillic, CJK, Arabic and emoji, with the box of every cluster and a caret that walks by string index.
7. **A paragraph wrapped for each frame**: its wrap width goes from 720 to 300 and back; line boxes and baselines come from the measurer.
8. **Charts**: two charts from `canvas:chart-draw-list`, in the theme's light scheme and then in its dark one.

`record` draws the frames, reads each one back and pipes its pixels to `ffmpeg`; there is no screen capture and no file in between. The command is in [`src/record.lisp`](src/record.lisp). In this folder:

```powershell
cl-repo.cmd run -- sbcl --noinform --non-interactive --no-userinit --eval "(require :asdf)" --eval "(asdf:load-system :harness-demos-ui-impeller-canvas)" --eval "(harness-demos-ui-impeller-canvas:record)"
```

## Known limits

- **A layer in the last frames can end the process** ([cl-stack-impeller#4](https://github.com/egao1980/cl-stack-impeller/issues/4)). When the GL context is destroyed within five frames of a translucent layer over overlapping shapes, the process can die with no Lisp condition. Every session of this demo therefore ends with eight pictures without a layer (`draw-plain-frames` in [`src/session.lisp`](src/session.lisp)). A program of your own has to do the same until that is fixed.
- **Edges are not antialiased** on paths, turned rects, rounded rects and slanted lines; ovals and text are. The video's frames are drawn at two pixels a unit, and `ffmpeg` halves them.
- **A moving source rectangle leaves textures behind.** The backend cuts out one texture for each different set of texels a source rectangle touches, and keeps it until the image's own is released: after scene 5 the renderer holds 58.
- **A flag emoji shows as two letters**: Windows' emoji font has no flags. It is still one cluster.
