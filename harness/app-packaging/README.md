# One application, three packages: app-package-protocol

`harness-demos-app-packaging` builds one small command-line program, describes it once and packages it with the three backends of **[app-package-protocol](https://github.com/egao1980/app-package-protocol) 0.1.0**: [`.deb`](https://github.com/egao1980/app-package-backend-deb), [macOS `.app.tar.gz`](https://github.com/egao1980/app-package-backend-macos) and [Windows zip](https://github.com/egao1980/app-package-backend-windows).

The program is [`greeter/`](greeter/greeter.lisp), a system of its own on `cl-stack-cli`. `--where` prints the path that `app-package-runtime` finds for its resource file.

1. **Build.** `bundle-application` runs `cl-repo bundle greeter`, which writes `greeter/dist/greeter/`.
2. **Describe.** One `make-application`: the bundle as the `:program`, a text file as a `:resource`, a command on the PATH, an icon made in memory, a desktop entry, a service, a Debian requirement.
3. **Package for three targets.** For each: the features it leaves out (`unsupported-feature` warnings), the package's name, size and SHA-256, some generated files (control file and systemd unit, `Info.plist`, `services.json`), and the files read back from the package.
4. **Run it.** The package for this machine's OS is unpacked into a temporary directory and its program is run there. It finds its resource inside the unpacked package.
5. **Conditions.** The same package again: `package-exists`, replaced through the `continue` restart. A description without a maintainer: the `.deb` backend's `invalid-application` with its problems.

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

Needs SBCL and `cl-repo` on the PATH (with Roswell: `ros +Q run --` in place of `sbcl`). A run exits 1 when a step does not do what it should. Temporary directories are removed at the end; the bundle stays in `greeter/dist/`, which git ignores.

[`demo-output.txt`](demo-output.txt) is a run on Windows, without the lines `cl-repo` and the compiler print first. Temporary paths are printed as `<tmp>/`. The package's size and SHA-256 change from run to run, because each `cl-repo bundle` saves a new image; packaging the same bundle twice gives the same bytes (step 5).

## Another application

[`src/report.lisp`](src/report.lisp) knows nothing about `greeter`. `(report-package application backend directory)` builds and prints the report of step 3 for any description, and returns the `package-result`; `(unpack-package result directory)` unpacks it.

## Found on the way

- [process-protocol#71](https://github.com/egao1980/process-protocol/issues/71): on Windows `find-program "cl-repo"` does not find `cl-repo.cmd`; the demo asks for the file by its full name.