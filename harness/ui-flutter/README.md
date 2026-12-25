# ui-flutter demo: a run behind a WebSocket, for the Flutter shell

`harness-demos-ui-flutter` runs **ui-wire 0.2.0**, system `ui-wire/ws`, from GHCR: the UI wire over a WebSocket, which is what the Flutter shells of [ui-flutter](https://github.com/egao1980/ui-flutter) dial. It has two parts:

- `run-demos` puts ui-wire's own view in the shell's place and checks itself. One process, real sockets on 127.0.0.1, no display and no Flutter.
- `serve-gallery` runs a gallery program behind a listener for a real shell ([below](#with-the-flutter-shell-by-hand)).

Brief: cl-stack [`docs/capabilities/ui.md`](https://github.com/egao1980/cl-stack/blob/main/docs/capabilities/ui.md), "`ui-wire/ws` contract". The wire itself (at most once, resync, the outbox) is shown in [`../ui-wire/`](../ui-wire/).

Every value printed comes from the run, the view or the server. The self-checks compare them with what the brief says, and the summary line counts the mismatches. Ports are free ones and printed as `PORT`. [`demo-output.txt`](demo-output.txt) is the output of the last run (Windows, SBCL 2.6.11, the published ui-wire 0.2.0 with ui-protocol 0.9.2), from the version line on.

## Run

```bash
cd harness/ui-flutter
cl-repo sync
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require :asdf)' \
  --eval '(asdf:load-system :harness-demos-ui-flutter)' \
  --eval '(uiop:quit (if (harness-demos-ui-flutter:run-demos) 0 1))' > demo-output.txt 2>&1
```

It needs SBCL and `cl-repo`. The forms use keywords, not strings, so the same line works through `cl-repo.cmd` on Windows. The exit status is 1 when a self-check fails or a section stops on an error.

## What each section shows

The program is the gallery's counter (`(gallery-program :counter)`) on the `ui-protocol/headless` backend. The listener's default `:on-accept`, `wire-serve`, hands what arrives to the run; the demo's thread steps the run and pumps the views.

1. **A view dials a run.** The URL of a listener on port 0, the subprotocol `ui-wire.1`, the tree the view builds. A click on `+` goes over the socket and the count comes back.
2. **Two views on one listener.** Each clicks once, both see both clicks, each has only its own result.
3. **The listener stops, the view comes back.** Both ends say `:away`. A click made meanwhile is queued. A new listener for the same endpoint and a new dial bring the view back, and the click is applied.
4. **Who may dial.**
   - By `Origin`: none, the listener's own page and a listed origin are admitted; a foreign one and `null` are not. The 403 names the rule, `origin-not-allowed`.
   - By `Host`: a page whose name was rebound to 127.0.0.1 (DNS rebinding) gets a 403, `host-not-known`, also with a listed origin.
   - A plain GET of the wire path is answered 426, another path 404, or what `:app` answers.
   - The texts of the refusals are read with the stack's own HTTP client, which sends the handshake's headers with a GET.
5. **Conditions and restarts.** `wire-listener-open` for a host off loopback in front of an endpoint without `:authenticate`, and `continue`. A `type-error` for a `:path` without a slash, and `store-value`. `wire-dial-error` for a port nobody listens on.

## With the Flutter shell by hand

Build the shell in a checkout of [egao1980/ui-flutter](https://github.com/egao1980/ui-flutter):

```bash
cd ui-flutter/app
flutter build windows --release
```

Start the run end, in `harness/ui-flutter` after `cl-repo sync` (`cl-repo.cmd` on Windows):

```bash
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require :asdf)' --eval '(asdf:load-system :harness-demos-ui-flutter)' --eval '(harness-demos-ui-flutter:serve-gallery :counter :port 7000)'
```

It prints the URL and the shell's command line, and serves until Ctrl-C. Then start the shell, in the directory of the built `ui_flutter_shell.exe`:

```bash
ui_flutter_shell.exe --url=ws://127.0.0.1:7000/ws --connect
```

`:form` in place of `:counter` serves the form; `(stack-ui-gallery:gallery-names)` lists the others. The headless backend's time moves only when a program says so, so `:clock` stands still here.

| `:counter` | `:form` |
|------------|---------|
| ![The counter in the Windows shell: Count: 0, a + button and a disabled - button](screenshot-counter.png) | ![The form in the Windows shell: name, age, newsletter, colour and Save](screenshot-form.png) |

What was seen, on Windows 11 on 2026-12-25, with the Counter and the Form program: the window was shown, the view attached, and the shell attached again by itself when the run was replaced.

What was not:

- Clicks from the shell, in that check. The [recording](#recording) has them. The clicks in `demo-output.txt` are those of ui-wire's Lisp view.
- The web shell. It needs its static files served beside the wire, which waits on [middleware-protocol#6](https://github.com/egao1980/middleware-protocol/issues/6).

## Recording

[`recordings/desktop-shell.mp4`](recordings/desktop-shell.mp4) is the Windows shell on two runs, about half a minute:

1. The connect screen with the run's address, and a tap on Connect. The run's counter is drawn: `Count: 0`, `-` disabled.
2. `+` three times and `-` once. Each new count comes from the run.
3. The counter's process is stopped. The shell says it is offline and keeps the view. The form's process takes the same port, and the shell attaches to it by itself.
4. Name, age, newsletter and colour are filled in, and Save. The run answers `Saved Grace, 36, on, green`.

The gestures are made inside Flutter by the shell's own `integration_test/demo_recording_test.dart`, which waits for each of these texts and fails without them. No mouse or keyboard of Windows is involved, so no pointer is seen. It is a debug build with the debug banner off. ffmpeg captures the shell's window by its title, so nothing else is in the picture.

[`record.ps1`](record.ps1) makes it again, on Windows. It needs `flutter`, `cl-repo.cmd`, `ffmpeg` and `ffprobe` on `PATH`, and a checkout of [egao1980/ui-flutter](https://github.com/egao1980/ui-flutter):

```powershell
cd harness/ui-flutter
cl-repo.cmd sync
pwsh record.ps1 -Shell PATH-TO/ui-flutter/app -Port 7471
```

It loads both runs first, which takes a few minutes, and stops what it started at the end. The exit status is 1 when the test fails.
