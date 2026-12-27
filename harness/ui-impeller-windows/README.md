# ui-impeller-windows demo: two windows, a tray, drops and drawings

`harness-demos-ui-impeller-windows` runs what **ui-backend-impeller 0.4.0** adds, the [ui-protocol](https://github.com/egao1980/ui-protocol) backend that draws every widget itself in an SDL3 window. It is slice UI6 of the self-drawn backend ([cl-stack#1241](https://github.com/egao1980/cl-stack/issues/1241)). The demo uses exported API only.

The program is the desk of a walking club ([`src/club.lisp`](src/club.lisp)), an ordinary ui-protocol program with one model: a window with the routes, a window with the map, and a tray. A script uses it as a person would and compares each result with what it should be.

[`ui-impeller-windows.mp4`](ui-impeller-windows.mp4) is the video. [`demo-output.txt`](demo-output.txt) is the last transcript: its first lines name the versions, where the systems came from and the driver that drew, its last line counts the self-checks that failed. This repository's CI does not run this demo; it is run by hand.

## What it needs

- PowerShell 7 (`pwsh`), [`cl-repo`](https://github.com/egao1980/cl-repository) and SBCL on the path; on Windows also in Roswell's folder. The video needs `ffmpeg`.
- A desktop session and OpenGL ES 3, or Metal on macOS. On Linux without a screen: a virtual display, where Mesa's software driver will do.
- The network for the first run: `cl-repo` fetches the published packages, the native libraries among them. If an older version resolves, delete `cl-repo.lock` in this folder and run again.

It has been run on Windows 11 only. Nothing in it is made for Windows, but Linux and macOS have not been tried.

## Run

From this repository's folder:

```powershell
pwsh harness/ui-impeller-windows/run.ps1 demo    # writes demo-output.txt
pwsh harness/ui-impeller-windows/run.ps1 video   # writes ui-impeller-windows.mp4
```

The exit code is 0 when every check held. The first run compiles the libraries, which takes some minutes. On a Mac somebody works at, set `SDL_MAC_BACKGROUND_APP=1`.

**No window is shown and nothing takes your focus.** Both windows stay hidden for the whole run, and the pointer, the drops and the choices go to this program only.

## What the script shows

[`src/script.lisp`](src/script.lisp).

| Step | In the video | What |
|------|------|------|
| 1 | 0:00 | One run with two windows (`:windows :all`), on one Impeller context |
| 2 | 0:02 | A table with `:row-key`. A route is chosen and the table sorted by length, up and down: the same route stays chosen, and each row and cell keeps the id a client knows it by. A click on an id from before the sorts means the same route |
| 3 | 0:06 | The tree as a client is given it: "Harbour path, 1 of 2" |
| 4 | 0:09 | A walk is dragged from the tree to next Sunday. A closed one is refused by a rule of the program (`club-rules`), and the program hears nothing |
| 5 | 0:14 | A file dropped on the first window becomes a route. A text dropped on a field goes into it, one dropped elsewhere goes to the window |
| 6 | 0:19 | A line is drawn on a `drawing-view` with the pointer. Then a walker goes along it, in the map and in the profile below |
| 7 | 0:25 | The tray as data. Its entry stops the walker, and lets him go on |
| 8 | 0:27 | A `constrained` layout while the window gets wider: the card keeps three parts of the width and the tree two |
| 9 | | Quit, chosen in the tray, ends the run, and no native thing is left |
| 10 | | The refused drop of step 4 again, without the rule: now it is planned |

## The video

29.6 seconds, 1200 by 728, 30 frames a second, 0.4 MB, H.264: the same script with the same checks. The two windows are read back from the hidden windows with `ui-capture` in the backend's `:frame-hook`, put side by side and piped to `ffmpeg`. It is no picture of a desktop. The title strips, the captions, the tray's panel, the pointer (blue while its button is down), the sheet of paper and the orange frame are added by the demo.

## What is not shown

- **A tray icon.** A backend with hidden windows makes none. The panel is `rendered-trays`, and a choice is given to the core as the window system gives it.
- **A hand.** The pointer and the drops are SDL's own events, queued for this program's windows. Nobody dragged from a real desktop or at a real border.
- **A screen reader or another client.** Steps 2 and 3 read the data one would get. A real client is in [`ui-impeller-a11y`](../ui-impeller-a11y/).
- **A drag out to the desktop.** SDL has no function for it.
- **F6 to the next window.** It raises a window, and these are hidden.
