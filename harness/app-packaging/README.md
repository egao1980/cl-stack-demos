# One application, three packages: app-package-protocol

`harness-demos-app-packaging` builds one small command-line program, describes it once and packages it with the three backends of **[app-package-protocol](https://github.com/egao1980/app-package-protocol) 0.2.0**: [`.deb`](https://github.com/egao1980/app-package-backend-deb), [macOS `.app.tar.gz`](https://github.com/egao1980/app-package-backend-macos) and [Windows zip](https://github.com/egao1980/app-package-backend-windows).

The program is [`greeter/`](greeter/greeter.lisp), a system of its own on `cl-stack-cli`. `--where` prints the path that `app-package-runtime` finds for its resource file.

1. **Build.** `bundle-application` runs `cl-repo bundle greeter`, which writes `greeter/dist/greeter/` and says what is in it in `bundle.sexp`. The demo prints its main facts.
2. **Describe.** One `make-application`: the bundle as the `:program`, a text file as a `:resource`, a command on the PATH, an icon made in memory, a desktop entry, a service, a Debian requirement.
3. **Package for three targets.** For each: the features it leaves out (`unsupported-feature` warnings), the package's name, size and SHA-256, some generated files (control file and systemd unit, `Info.plist`, `services.json`), and the files read back from the package.
4. **Run it.** The package for this machine's OS is unpacked into a temporary directory and its program is run there. It finds its resource inside the unpacked package.
5. **Conditions.** The same package again: `package-exists`, replaced through the `continue` restart. A description without a maintainer: the `.deb` backend's `invalid-application` with its problems. The console program described as one with a window: the Windows backend refuses it, because `bundle.sexp` says that it was built without `--gui`.

A second part does the same for [a program with a window](#a-program-with-a-window-windows), on Windows, with a [film](hello-window.mp4) of its start.

## Which packages are real

A package can be written on any OS, but `cl-repo bundle` makes an executable for the OS it runs on. So only the package for this machine's OS holds a program that runs on its target.

| Run on | `.deb` | macOS `.app.tar.gz` | Windows zip |
|--------|--------|---------------------|-------------|
| Linux | real, run in step 4 | built, with a Linux executable | refused |
| macOS | built, with a macOS executable | real, run in step 4 | refused |
| Windows | refused | refused | real, run in step 4 |

"Refused" is the backend's own check: the program is `greeter.exe` on Windows and `greeter` elsewhere, so the other side reports `:missing-executable`. The demo prints that and skips the target. The harness workflow runs the demo on all three systems.

Nothing is installed: no service is registered and no install script is run. The service shows how each target maps one. A Windows service has to answer the service control manager, which this program does not do, so there it could be registered but not started.

## Run

```bash
cd harness/app-packaging
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-app-packaging")' \
  --eval '(uiop:quit (if (harness-demos-app-packaging:run-demos) 0 1))' > demo-output.txt 2>&1
```

Needs SBCL and `cl-repo` 0.57.0 or later on the PATH (with Roswell: `ros +Q run --` in place of `sbcl`). A run exits 1 when a step does not do what it should. Temporary directories are removed at the end; the bundle stays in `greeter/dist/`, which git ignores.

[`demo-output.txt`](demo-output.txt) is a run on Windows, without the lines `cl-repo` and the compiler print first. Temporary paths are printed as `<tmp>/`. The package's size and SHA-256 change from run to run, because each `cl-repo bundle` saves a new image; packaging the same bundle twice gives the same bytes (step 5).

## A program with a window (Windows)

[`hello-window/`](hello-window/hello-window.lisp) is a `ui-protocol` program with the webview backend: a picture, a text and a button. `run-ui-demo` packages it for Windows, unpacks the zip and starts the program from there. It opens straight in its window, with no console.

[`hello-window.mp4`](hello-window.mp4) is that start, seven seconds; [`ui-demo-output.txt`](ui-demo-output.txt) is the run that made it.

```bash
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require :asdf)' \
  --eval '(asdf:load-system :harness-demos-app-packaging)' \
  --eval '(uiop:quit (if (harness-demos-app-packaging:run-ui-demo) 0 1))' > ui-demo-output.txt 2>&1
```

With Roswell, use `ros dynamic-space-size=4096 run --` in place of `sbcl`: its default heap of 1 GB is too small to unpack this package, whose executable has 112 MB ([compression-protocol#71](https://github.com/egao1980/compression-protocol/issues/71)).

It needs Windows with the WebView2 runtime (part of Windows 11), a desktop session, PowerShell 7 and ffmpeg, and writes `hello-window.mp4` anew. `(run-ui-demo :video nil)` makes no film and needs no ffmpeg. The window closes by itself (`--close-after 7`).

What makes it work, all in `describe-hello-window` ([`src/window.lisp`](src/window.lisp)) and the program:

- **No console.** The entry point is `:kind :gui`. `bundle-application` with `:gui t` runs `cl-repo bundle --gui`, which builds the executable for the Windows GUI subsystem. The backend packages it unchanged.
- **Native libraries.** `cl-repo bundle` puts the webview's library and the others beside the executable; they are part of the `:program` payload.
- **The picture** is a file of the page, a payload of role `:resource`. The program finds it with `app-package-runtime:resource-path` and gives it to the page.
- **The helper program** `cl-stack-webview-helper.exe` is in the package: `cl-repo bundle` copies it beside its library, so it needs no payload of role `:helper`. The program does not use it yet. With `:mode :helper` the packaged program ran the helper of the build machine's store, not the package's ([cl-stack-webview#10](https://github.com/egao1980/cl-stack-webview/issues/10)), and a terminal window opened beside it ([process-protocol#74](https://github.com/egao1980/process-protocol/issues/74)). So the window belongs to the program's own process (`:mode :in-process`).

[`start-window.ps1`](start-window.ps1) starts the program as a double click does (`Start-Process`, no standard streams) and checks from outside:

- the process runs and has a visible main window with the right title;
- Windows' accessibility interface (UI Automation) finds the button, the picture and the text "Installed from a windows-portable package.", and after a press of the button the new text;
- the native libraries in the process are the package's, not those in the build machine's store;
- no console host runs under the program and no console window is new. This is one look, while the window is open. A separate watch, about 30 looks a second from before the start until after the end, found none either in `:in-process` mode, and found the terminal window of `:helper` mode;
- the program ends by itself with exit code 0 and leaves no process;
- the film plays and is not blank: `ffprobe` counts its frames, ffmpeg's `signalstats` gives the brightness range of each frame and says how many differ from the one before.

The film is made of pictures of this one window (`PrintWindow`), which ffmpeg joins. Nothing else on the desktop can get into it.

Not shown:

- **Linux and macOS.** No window was started there from a `.deb` or an `.app`, neither by hand nor in CI. The backends write a desktop entry with `Terminal=false` and an `.app` for Finder; this demo does not check that they open.
- **CI.** The harness workflow runs `run-demos` only. As the other demos with real windows, this one is run by hand.
- **A machine without Lisp.** It ran on the machine that built it.
- **Installing.** `install.ps1` (Start Menu entry) is in the package and is not run. The package's icon is for that shortcut: the window itself still has a stock icon, as the film shows.
## Another application

[`src/report.lisp`](src/report.lisp) knows nothing about `greeter`. `(report-package application backend directory)` builds and prints the report of step 3 for any description, and returns the `package-result`; `(unpack-package result directory)` unpacks it.

## Found on the way

- [process-protocol#71](https://github.com/egao1980/process-protocol/issues/71): on Windows `find-program "cl-repo"` does not find `cl-repo.cmd`; the demo asks for the file by its full name.