# A Windows GUI program with cl-repo bundle

[`app/`](app/) is a small window (ui-protocol on ui-backend-webview): a name field, a button, a greeting. [`run-demo.ps1`](run-demo.ps1) makes a program of it with `cl-repo bundle`, copies the result elsewhere and starts it the way a double click does. It shows what `cl-repo` 0.57.0 added for such programs ([cl-repository#350](https://github.com/egao1980/cl-repository/issues/350)):

```lisp
:entry-point "greeter:main"
:properties (:cl-repo (:bundle (:gui t :log-file "greeter.log")))
```

The same from the command line: `cl-repo bundle --gui --log-file greeter.log`.

[`greeter.mp4`](greeter.mp4) shows the window in use, in the bundled program. [`demo-output.txt`](demo-output.txt) is one run (Windows 11, SBCL 2.6.11).

## Run

```powershell
cd harness/bundle-gui
pwsh run-demo.ps1 > demo-output.txt
```

Windows only. It needs `cl-repo` 0.57.0 or later on `PATH` (or its path in `CL_REPO`) and the WebView2 runtime, which Windows 11 has. With `ffmpeg` on `PATH` it also makes `greeter.mp4` from pictures the program takes of its own window (`ui-capture`). A window opens three times for a few seconds. Exit code 1 when a check fails.

## What each step shows

1. **The bundle.** Beside the program: seven DLLs, and `cl-stack-webview-helper.exe`, a program that lies next to `cl-stack-webview.dll` in its package. The last line of the output is the bundle's directory, for scripts.
2. **`bundle.sexp`** lists what is there: program, libraries, helper programs, data files, licences, Lisp, platform, `:gui` or `:console`. An installer is made from this list.
3. **The files**, and the subsystem in the program's header: 2, so Windows opens no console window for it.
4. **A start without a console.** Windows gives the program no standard output, so what it prints goes to `%LOCALAPPDATA%\greeter\greeter.log`. An unhandled error would leave its backtrace there.
5. **`--helper`**: the window belongs to the helper program of the bundle instead of `greeter.exe`.
6. **`--helper` with the helper program deleted.** ui-backend-webview signals `webview-mode-unavailable`; the program takes the restart `use-value` with `:in-process` and shows the window itself.

"compilation unit aborted" in a log is harmless: SBCL was still compiling a constructor in a thread of the local HTTP server when the program ended.

## Found on the way

- cl-stack-webview looks for its helper where it was on the build machine. `main` calls `load-natives` with the bundle's directory until that is fixed ([cl-stack-webview#10](https://github.com/egao1980/cl-stack-webview/issues/10)).
- The helper is a console program, so with `--helper` a terminal window opens beside the greeter ([cl-stack-webview#3](https://github.com/egao1980/cl-stack-webview/issues/3), [process-protocol#74](https://github.com/egao1980/process-protocol/issues/74)). The default, `:in-process`, opens none: measured on 2026-12-31 by looking at the program's processes and at the desktop's console and terminal windows about 30 times a second, from before the start until after the end. The same watch sees the helper's console host and its terminal window with `--helper`.
