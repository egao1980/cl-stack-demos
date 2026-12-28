# ui-flutter demo: a run behind a WebSocket, and the Lisp side of the Flutter shell

`harness-demos-ui-flutter` runs **ui-wire 0.13.0** from GHCR: the UI wire over a WebSocket (`ui-wire/ws`), with its credentials and pairing codes, which is what the Flutter shells of [ui-flutter](https://github.com/egao1980/ui-flutter) dial, and **ui-flutter 0.12.0**, the Lisp side of those shells. It has three parts:

- `run-demos` checks itself, with no display. Sections 1 to 5 put ui-wire's own view in the shell's place: one process, real sockets on 127.0.0.1. Sections 6 to 9 are ui-flutter's, 10 and 11 the pairing, 12 is wire 1.2, 13 the keyboard's drags, 14 a layout the run solves; 7 needs a Dart toolchain, 9 and 11 to 14 a web build of the shell and a browser, and what is missing is left out.
- `serve-gallery` runs a gallery program behind a listener for a real shell ([below](#with-the-flutter-shell-by-hand)), and serves its page too when asked ([below](#the-web-shell-by-hand)).
- `film-web-shell` and `film-pairing` show the page in a browser window for the [recordings](#recordings); `film-shelf`, `film-keys` and `film-layout` make theirs with no window.

Brief: cl-stack [`docs/capabilities/ui.md`](https://github.com/egao1980/cl-stack/blob/main/docs/capabilities/ui.md), "`ui-wire/ws` contract", "UFL Lisp side contract", "UFL web shell contract", "ui-wire pairing and credentials contract" and "UFL pairing contract". The wire itself (at most once, resync, the outbox) is shown in [`../ui-wire/`](../ui-wire/).

Every value printed comes from the run, the view, the server, the page or a started process. The self-checks compare them with what the brief says, and the summary line counts the mismatches. Ports are free ones and printed as `PORT`; of a token or a code only the shape is printed, `XXXX-XXXX`. [`demo-output.txt`](demo-output.txt) is the output of the last run (Windows, SBCL 2.6.11, the published ui-wire 0.11.0 and ui-flutter 0.11.0 with ui-protocol 0.25.0), from the version line on, without the lines of the log. It was captured with everything there: 137 self-checks. [`demo-output-opener.txt`](demo-output-opener.txt) is the opener part of section 9 on macOS, with ui-flutter 0.7.0. What is missing is said in one line, `... not run ...`:

| Missing | Left out |
|---------|----------|
| Chrome, Chromium and Edge | the page in a browser, in sections 9 and 11 to 14 |
| the web build | all of section 9 but the opener, and sections 11 to 14 |
| a Dart toolchain | section 7 |

## Run

```bash
cd harness/ui-flutter
cl-repo sync
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require :asdf)' \
  --eval '(asdf:load-system :harness-demos-ui-flutter)' \
  --eval '(uiop:quit (if (harness-demos-ui-flutter:run-demos :web-build "PATH-TO/ui-flutter/app/build/web/") 0 1))' > demo-output.txt 2>&1
```

It needs SBCL and `cl-repo`. In PowerShell with `cl-repo.cmd`, write the quotes of the path as `\"`. The exit status is 1 when a self-check fails or a section stops on an error.

Sections 9 and 11 to 14 serve a web build of the shell, which the published ui-flutter does not hold. Make one in a checkout ([below](#the-web-shell-by-hand)) and give its directory as `:web-build`, or set `ui-flutter:*web-build*`; `(run-demos)` with neither leaves the page out. The browser is the one `stack-browser:find-browser-executable` finds, and its name is in the output.

Section 7 looks for `dart` under `FLUTTER_ROOT`, then on `PATH`. For the whole output set `FLUTTER_ROOT` to a Flutter SDK, and `PUB_CACHE` if the package cache is not in its usual place, for example in PowerShell:

```powershell
$env:FLUTTER_ROOT = 'D:\flutter'; $env:PUB_CACHE = 'D:\pub-cache'
```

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
5. **Conditions and restarts.** `wire-listener-open` for a host off loopback in front of an endpoint without `:authenticate`, and `continue`. `wire-listener-cleartext` for a listener without TLS that has a credential store and a name off loopback, and `continue`; the listener is bound to 127.0.0.1 all the same. A `type-error` for a `:path` without a slash, and `store-value`. `wire-dial-error` for a port nobody listens on.
6. **Gallery sessions.** They are `ui-wire/sessions`' now. The names; the counter's session recorded and its first lines; the same text a second time and in the copy the Dart tests of the installed ui-flutter read; ui-wire's own view plays it.
7. **The Lisp player against the Dart end.** One Dart process plays seven of ui-wire's published view scripts, three of them of wire 1.2 and one of 1.3. A script with a wrong step fails at that step, and the process serves on. `dart-not-found`, and `use-value`.
8. **Launching the shell.** `launch-shell` on a stand-in, [`stand-in/shell.lisp`](stand-in/shell.lisp), which writes down its arguments and its standard input.
   - The token is on standard input and in no argument. A token function is called once.
   - A token with a line end is refused, with a report that does not show it.
   - `shell-not-found`, and `use-value`.
   - `built-shell-pathname`, the place of this machine's build.
   - `shell-alive-p`, a `shell-wait` that runs out, `stop-shell`.
9. **The web shell.** `serve-shell` puts the page and the wire of the counter on one port.
   - `web-build-problems` of the build is empty. `web-build-not-found`, and `use-value`.
   - The files, read with the stack's own HTTP client: status, type and `Cache-Control`, `no-cache` but for the icons. The policy, `nosniff` and `no-referrer` are on every answer, a 404 too. A path that leads out of the build is a 404.
   - The page in a headless browser, driven with `browser-protocol`: it attaches with nothing typed, a mouse click on its `+` changes the run's model, and the page shows the new count.
   - `stop-served-shell`, and a dial that finds nobody.
   - `launch-shell` with `:target :web`, through process-protocol's `open-url` on the stand-in (0.7.0): the URL is its only argument. A URL with a blank is refused, `shell-url-error`. An opener that is not there is `url-opener-error`, and `use-value` takes a function.
10. **Credentials.** An endpoint with a credential store.
   - A view without a token is refused. `issue-credential` gives one, and a view attaches with it. It acts for the credential's principal, not for the one its hello named.
   - Revoked: the view's next click is not taken, its session ends, and the token is refused from then on.
11. **The page pairs.** The page in a headless browser, on the counter behind a store.
   - Refused without a token, it shows its connect screen. A code from `issue-pairing-code` is typed there, and the page shows the run. The browser keeps nothing: no hash, no storage, no cookie.
   - The credential is revoked, and the page says so in words with nobody touching it.
   - `pairing-url`: the page opened with a code in the fragment shows it on the connect screen, and the code has left the address. Two seconds later the store still knows no new credential: nothing is sent before Connect is pressed. Then the page attaches.
   - A link with something else in the place of the code: the page says that it cannot be read.
12. **Pictures, a class of the program's own, and drags.** The page in a headless browser, on a tea shelf ([`src/shelf.lisp`](src/shelf.lisp)). [Filmed](#pictures-and-drags).
   - Two pictures are declared with `:assets`. Another port serves them, and `serve-shell` takes its origin from the endpoint into the page's policy (ui-flutter 0.11.0). One is there; for the other the page shows its `:alt` in a box.
   - The teas are in a `tile`, a class of the program. The run tells the page that a tile is a stack.
   - A tea is dragged below another, and one into the basket. The run's model has both.
   - The basket itself is dragged onto the teas. The page says which node it drags, and a rule of the program refuses.
   - An origin with a path is `asset-origin-error`; `continue` leaves it out.
13. **The same drags without a pointer** (ui-flutter 0.10.0). The tea shelf again, with the keyboard alone ([`src/keys.lisp`](src/keys.lisp)); the program is the same. [Filmed](#drags-with-the-keyboard).
   - `Ctrl+X` picks a tea up, the arrows and End go from place to place, Tab to the next target, Enter puts it down. The output has each key and what the page says after it.
   - The rule that refused the basket refuses it here, and the page says why. Escape lets go, and nothing is sent.
   - The run's model ends as it does with the mouse.
14. **The run lays out a `constrained` container** (ui-flutter 0.12.0, wire 1.3). Three panels in a row, a text that wraps and a line under it, and two buttons at the right ([`src/layout.lisp`](src/layout.lisp)). [Filmed](#a-layout-the-run-solves).
   - The page says how large it and its nodes are, `ui-layout` solves at the run, and the page puts them where the run says. The output has the rectangles at three widths, and compares them with where the page shows the nodes.
   - A narrow page wraps the text. Its height comes one answer after its width, the line under it goes down, and then the run has nothing more to say.
   - The same program on a run that solves nothing, which is also what a ui-wire before 0.13.0 gives: a stack.

## With the Flutter shell by hand

Build the shell in a checkout of [egao1980/ui-flutter](https://github.com/egao1980/ui-flutter):

```bash
cd ui-flutter/app
flutter build windows --release   # or macos, or linux, on that system
```

Start the run end and the shell on it with one command, in `harness/ui-flutter` after `cl-repo sync`:

```bash
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require :asdf)' --eval '(asdf:load-system :harness-demos-ui-flutter)' --eval '(harness-demos-ui-flutter:serve-gallery :counter :port 7000 :shell "PATH-TO/ui_flutter_shell.exe")'
```

In PowerShell with `cl-repo.cmd`, write the quotes of the path as `\"`:

```powershell
cl-repo.cmd run -- sbcl --non-interactive --no-userinit --eval '(require :asdf)' --eval '(asdf:load-system :harness-demos-ui-flutter)' --eval '(harness-demos-ui-flutter:serve-gallery :counter :port 7000 :shell \"D:/PATH-TO/ui_flutter_shell.exe\")'
```

The built shell is `app/build/windows/x64/runner/Release/ui_flutter_shell.exe` in the checkout; `(ui-flutter:built-shell-pathname)` names the place on macOS and Linux too. `:shell` calls `launch-shell` on the listener's URL once it listens, and stops the shell when the serving ends, with Ctrl-C. Closing the shell's window does not end the serving. `:shell t` takes what `ui-flutter:find-shell` finds: `ui-flutter:*shell-executable*`, or a shell built inside the ui-flutter that is loaded, which the installed one has not.

Without `:shell` it prints the URL and the shell's command line, to start by hand:

```bash
ui_flutter_shell.exe --url=ws://127.0.0.1:7000/ws --connect
```
`:form` in place of `:counter` serves the form; `(stack-ui-gallery:gallery-names)` lists the others. The headless backend's time moves only when a program says so, so `:clock` stands still here.

| `:counter` | `:form` |
|------------|---------|
| ![The counter in the Windows shell: Count: 0, a + button and a disabled - button](screenshot-counter.png) | ![The form in the Windows shell: name, age, newsletter, colour and Save](screenshot-form.png) |

What was seen, on Windows 11 on 2026-12-25, with the Counter and the Form program: the window was shown, the view attached, and the shell attached again by itself when the run was replaced. `launch-shell` started the built shell, its view attached, and `stop-shell` ended it. `serve-gallery` with `:shell` was tried with the stand-in only.

What was not:

- Clicks from the shell, in that check. The [recording](#the-desktop-shell) has them. The clicks in `demo-output.txt` are those of ui-wire's Lisp view.
- The system's own opener of URLs, which `launch-shell` with `:target :web` starts: the demo gives it a stand-in, since the real one opens a tab in your browser.
- The web shell in Firefox and Safari. Chrome was used here.
- The desktop shell on Intel Macs, on Linux arm64, and in a Linux desktop session or on Wayland. `serve-gallery` was not run on macOS or Linux; the shells there were run by ui-flutter's own tests ([below](#the-macos-and-linux-shells)).

## The web shell by hand

Build the page in a checkout of [egao1980/ui-flutter](https://github.com/egao1980/ui-flutter):

```bash
cd ui-flutter/app
flutter build web --release --no-web-resources-cdn
```

Then give its directory to `serve-gallery` as `:web`, in `harness/ui-flutter`:

```powershell
cl-repo.cmd run -- sbcl --non-interactive --no-userinit --eval '(require :asdf)' --eval '(asdf:load-system :harness-demos-ui-flutter)' --eval '(harness-demos-ui-flutter:serve-gallery :counter :port 7000 :web \"D:/PATH-TO/ui-flutter/app/build/web/\")'
```

It prints the page's URL, `http://127.0.0.1:7000/`, to open in a browser. The desktop shell can dial the same port. `:web t` takes what `ui-flutter:find-web-build` finds.

## Recordings

| File | Shows | Made by |
|------|-------|---------|
| [`recordings/desktop-shell.mp4`](recordings/desktop-shell.mp4) | the Windows shell | [`record.ps1`](record.ps1) |
| [`recordings/macos-shell.mp4`](recordings/macos-shell.mp4) | the macOS shell | [`record-ci.ps1`](record-ci.ps1), from a CI run |
| [`recordings/linux-shell.mp4`](recordings/linux-shell.mp4) | the Linux shell | [`record-ci.ps1`](record-ci.ps1), from a CI run |
| [`recordings/web-shell.mp4`](recordings/web-shell.mp4) | the web shell in a Chrome window | [`record-web.ps1`](record-web.ps1) |
| [`recordings/pairing.mp4`](recordings/pairing.mp4) | the page pairs, and is told that its credential was revoked | [`record-web.ps1`](record-web.ps1) `-Film pairing` |
| [`recordings/pictures-and-drag.mp4`](recordings/pictures-and-drag.mp4) | a picture, a placeholder, and nodes dragged in the page | [`record-shelf.ps1`](record-shelf.ps1), with no window |
| [`recordings/keyboard-drag.mp4`](recordings/keyboard-drag.mp4) | the same drags with the keyboard | [`record-shelf.ps1`](record-shelf.ps1) `-Film keys`, with no window |
| [`recordings/approvals.mp4`](recordings/approvals.mp4) | an approval queue, answered with the keyboard | [`record-shelf.ps1`](record-shelf.ps1) `-Film approvals`, with no window |
| [`recordings/constrained-resize.mp4`](recordings/constrained-resize.mp4) | a `constrained` container while its window is resized, beside the same program as a stack | [`record-layout.ps1`](record-layout.ps1), with no window |
| [`recordings/macos-drag.mp4`](recordings/macos-drag.mp4), [`linux-drag.mp4`](recordings/linux-drag.mp4) | a picture, a drag with the mouse and one with the keys in the desktop shells | [`record-ci.ps1`](record-ci.ps1) `-Film drag`, from a CI run |

### The desktop shell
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

### The macOS and Linux shells

[`recordings/macos-shell.mp4`](recordings/macos-shell.mp4) and [`recordings/linux-shell.mp4`](recordings/linux-shell.mp4) show the same four steps as the Windows film, from the same test, 27 seconds each. They were recorded in ui-flutter's workflow `desktop.yml` ([run 51885483761](https://github.com/egao1980/ui-flutter/actions/runs/51885483761), 2026-12-26), where the runs and the shell were in one job and on 127.0.0.1:

- **macOS:** GitHub's hosted `macos-latest`, macOS 26.7.3 on arm64. The system's own `screencapture` filmed the screen; the film is cut to the shell's window and to the time of the test.
- **Linux:** GitHub's hosted `ubuntu-latest`, x86-64, in the stack's CI container. The display is Xvfb without a window manager, so the window has no frame and fills the screen. Xvfb keeps its screen in a file; the film is that file, copied about twelve times a second.

To make them again, start the workflow and give the run's number. It needs `gh`, `ffmpeg` and `ffprobe` on `PATH`:

```powershell
gh workflow run desktop.yml -R egao1980/ui-flutter
pwsh record-ci.ps1 -Run RUN-NUMBER
```

GitHub keeps the raw films for a limited time.

### The web shell

[`recordings/web-shell.mp4`](recordings/web-shell.mp4) is the page in a Chrome window, 20 seconds:

1. The window is emptied and the page loaded. It attaches with nothing typed: `Count: 0`.
2. `+` four times and `-` once, about a second apart. Each new count comes from the run.
3. The page of a second run, the form. Name, age and newsletter are filled in, and Save. The run answers `Saved Ada, 36, on, red`.

`film-web-shell` ([`src/film.lisp`](src/film.lisp)) serves both runs, starts the browser with `browser-protocol` and makes the gestures over its DevTools protocol, so no pointer is seen. It waits for each of these texts and fails without them. The browser has a temporary profile, deleted at the end. ffmpeg captures its window by the title, so nothing else is in the picture; the browser runs without the GPU, since the capture of a window it draws is black.

To make it again, on Windows, with Chrome or Edge, and `sbcl`, `cl-repo.cmd`, `ffmpeg` and `ffprobe` on `PATH`:

```powershell
cd harness/ui-flutter
cl-repo.cmd sync
pwsh record-web.ps1 -WebBuild PATH-TO/ui-flutter/app/build/web -Port 7472
```

It uses the port and the next one. The exit status is 1 when the film fails.

### The pairing

[`recordings/pairing.mp4`](recordings/pairing.mp4) is the page in a Chrome window, and below it the forms the Lisp side evaluates with their values:

1. The page has no token and is refused: the connect screen.
2. `issue-pairing-code` gives a code. It is typed, and Connect: the counter, and two clicks on `+`.
3. `revoke-credential`. Nobody touches the page, and it ends the view: "Credential revoked", with what to do.
4. A second code, in the URL of the page. The page waits with the code filled in and says that a link brought it. Its address has no code any more, and the store still has the first credential alone. Connect is pressed, and the counter is there. This credential is revoked too.

Both codes that can be read are spent, and both credentials revoked, before the film ends; `film-pairing` fails when one is not. No token is shown.

```powershell
pwsh record-web.ps1 -WebBuild PATH-TO/ui-flutter/app/build/web -Film pairing -Port 7472
```

### Pictures and drags

[`recordings/pictures-and-drag.mp4`](recordings/pictures-and-drag.mp4) is the tea shelf of section 12, 15 seconds:

1. The picture the program declared (Flutter's logo stands in for a pot), and the box for the cup, which the server has not.
2. Green is dragged below White, then Black into the basket.
3. The basket is dragged onto White. The program's rule refuses it, and the page shows the reason.
4. White is dragged into the basket.

The browser is headless: `film-shelf` takes a picture of the page after every move of the mouse and ten a second between the drags, so no pointer is seen. It fails when the run's model is not what the drags should make of it.

```powershell
pwsh record-shelf.ps1 -WebBuild PATH-TO/ui-flutter/app/build/web
```

### Drags with the keyboard

[`recordings/keyboard-drag.mp4`](recordings/keyboard-drag.mp4) is section 13. The key that was pressed is shown in the corner; the demo puts it there, the shell does not. The bar at the bottom is the shell's: what is held, where it would land, and what came of it.

1. Green goes below White, with the arrow and End.
2. Black goes into the basket: Tab is the way from the teas to the basket.
3. The basket is put onto the teas. The rule refuses it, and the bar has the reason.
4. The basket is picked up, and Escape lets go.
5. White goes into the basket. Enter picks it up, since a tea has no action of its own.

```powershell
pwsh record-shelf.ps1 -WebBuild PATH-TO/ui-flutter/app/build/web -Film keys
```

### An approval queue

[`recordings/approvals.mp4`](recordings/approvals.mp4) shows ui-flutter 0.12.1 and ui-protocol 0.29.0 ([`src/approval.lisp`](src/approval.lisp)). The agent Bo asks to remove three files, and `ui-protocol/commands` asks the person. The caption is the demo's, not the shell's.

1. Tab goes to `Run`, and Enter removes `old.log`.
2. The question about `thesis.txt` starts at `Do not run`, not where the last answer was given.
3. Enter twice at once is one answer: the third question is still open. Enter once more, and the other files are still there.

```powershell
pwsh record-shelf.ps1 -WebBuild PATH-TO/ui-flutter/app/build/web -Film approvals
```

### A layout the run solves

[`recordings/constrained-resize.mp4`](recordings/constrained-resize.mp4) is section 14 in two pages, both of whose windows get narrower and wider again. On the left the run lays out the container: the panels share the width, the text wraps and what is under it makes room, the buttons stay at the right. On the right is the same program on a run that solves nothing: a stack. The grey is beside the window.

The browsers are headless: `film-layout` sets the width of the two pages and takes a picture of each, one after the other. The film is made of these pictures at ten a second, so it does not show how long an answer takes.

```powershell
pwsh record-layout.ps1 -WebBuild PATH-TO/ui-flutter/app/build/web
```

### Drags in the desktop shells

[`recordings/macos-drag.mp4`](recordings/macos-drag.mp4) and [`recordings/linux-drag.mp4`](recordings/linux-drag.mp4) are ui-flutter's `app/integration_test/pictures_and_drag_test.dart` in a real window, from its workflow `desktop.yml` ([run 52146462975](https://github.com/egao1980/ui-flutter/actions/runs/52146462975), 2026-12-27): a picture the run declares, `b.txt` dragged to the archive with a mouse, then `a.txt` picked up with the keys, let go, picked up again and put there. The gestures and keys are made inside Flutter: the orange cross is its mark for the test's mouse, and the desktop's own pointer stays where it is.

```powershell
gh workflow run desktop.yml -R egao1980/ui-flutter -f film=drag
pwsh record-ci.ps1 -Run RUN-NUMBER -Film drag
```
