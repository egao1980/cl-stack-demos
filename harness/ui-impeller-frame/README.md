# ui-impeller-frame demo: one frame drawn by Impeller from SBCL

`harness-demos-ui-impeller-frame` runs the two native packages under the self-drawn UI backend: **cl-stack-sdl3 3.4.22.0** (windows, events, the OpenGL ES context) and **cl-stack-impeller 1.4.0.0** (Flutter's 2D renderer). It uses their exported API only. It is slice UI1 of [cl-stack#1201](https://github.com/egao1980/cl-stack/issues/1201). Brief: cl-stack [`docs/capabilities/ui.md`](https://github.com/egao1980/cl-stack/blob/main/docs/capabilities/ui.md), "Self-drawn backend on Impeller (UI)". Applications use `ui-protocol`, not these packages.

Every value printed comes from the run, and the summary line counts the self-checks that failed. [`demo-output.txt`](demo-output.txt) is the last capture; its first lines say how it was made and where the systems came from. [`frame.png`](frame.png) is the picture that run read back. This repository's CI does not run this demo; it is run by hand.

## What it needs

- Windows x86-64: the only overlay of both packages so far.
- A GPU driver with an OpenGL ES 3 profile (no ANGLE is bundled), and a desktop session. Without the profile the demo stops with SDL's message.
- SBCL and `cl-repo`.

The window is hidden, so nothing appears on the desktop.

## Run

In PowerShell:

```powershell
cd harness\ui-impeller-frame
cl-repo.cmd run -- sbcl --non-interactive --no-userinit --eval "(require :asdf)" --eval "(asdf:load-system :harness-demos-ui-impeller-frame)" --eval "(harness-demos-ui-impeller-frame:main)" > demo-output.txt 2>&1
```

The forms use keywords, not strings, so the line works through `cl-repo.cmd`. `main` returns normally when every check held and signals an error otherwise, so the exit code is 0 or 1. The run also writes `frame.png` in this folder again.

Timings and versions change from run to run. The paragraph's height and its pixel count depend on the fonts of the system.

## What each section shows

1. **The libraries.** Both load with ASDF. The file names, the library versions and the platform pair.
2. **Text with no window.** A paragraph in Latin, Cyrillic, Japanese and Arabic laid out at 2000 and at 120 pixels: its height and line count.
3. **A window and a context.** A hidden SDL window with an OpenGL ES 3.0 context: the video driver and `GL_VERSION`.
4. **One frame.** An Impeller context on that GL context, its functions found through `sdl-gl-get-proc-address`. A display list (white fill, a red rectangle, the paragraph) is drawn into a framebuffer the demo owns and read back: two pixels, two counts, and the time from the start of SDL to the pixels.
5. **Presented and released.** The same display list goes to the window's own framebuffer, followed by one swap. Then the framebuffer and the Impeller objects are released, then the GL context, the window and SDL. The order matters: an Impeller context that outlives its GL context can end the process.
6. **The picture.** The pixels written as `frame.png` with image-protocol and image-backend-lisp, and decoded again to compare.
7. **A wake from a second thread.** `push-user-event` on one thread ends the `wait-event` of another.

All SDL, GL and Impeller calls are made on one thread with float traps masked. Only `push-user-event` and `sdl3-main-thread-p` are called from the second one.
