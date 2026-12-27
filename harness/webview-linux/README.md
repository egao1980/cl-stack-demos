# cl-stack-webview on Linux: windows, a capture, the thread rule

`harness-demos-webview-linux` opens WebKitGTK windows from a Lisp image through **cl-stack-webview 0.12.0.3**, the first version whose windows open on Linux. Apps do not call this binding, they use ui-protocol; the demo shows what `ui-backend-webview` stands on.

[`windows.mp4`](windows.mp4) is the run as a video and [`demo-output.txt`](demo-output.txt) its output. [`screenshot.png`](screenshot.png) is not a screen photo: it is what `webview-capture` returned.

![The page as webview-capture returned it](screenshot.png)

## What it shows

1. **A window.** A second thread dispatches thunks: a new title, a new size, another page. Then a capture, whose picture has the new size.
2. **A refusal.** WebKitGTK belongs to the thread that made the first webview, for the life of the process, and aborts the process elsewhere. `make-webview` on another thread signals `webview-wrong-thread` and the process goes on.
3. **A second window** on the first thread.
   - A thunk fails. The handler around `webview-run` takes the `continue` restart, and the loop goes on.
   - A script keeps the page busy for four seconds. A capture with a limit of one second ends after one second with a `webview-call-error`. The next one waits for the page and succeeds.

## Run

Linux with GTK 3 and WebKitGTK 4.1, SBCL and `cl-repo`. The script uses its own virtual display, so nothing opens on your desktop; it needs `Xvfb`, `xauth` and `ffmpeg`.

```bash
cd harness/webview-linux
./record.sh          # demo-output.txt, screenshot.png, windows.mp4; about 40 seconds
```

On your desktop, without a video:

```bash
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require :asdf)' \
  --eval '(asdf:load-system :harness-demos-webview-linux)' \
  --eval '(harness-demos-webview-linux:run-demo)'
```
