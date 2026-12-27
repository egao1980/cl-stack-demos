# ui-impeller-a11y demo: a drawn window read and used through UI Automation

`harness-demos-ui-impeller-a11y` runs the accessibility of **ui-backend-impeller 0.3.0**, the [ui-protocol](https://github.com/egao1980/ui-protocol) backend that draws every widget itself in an SDL3 window. Its tree goes to Windows through [cl-stack-accesskit](https://github.com/egao1980/cl-stack-accesskit). It is slice UI5 of the self-drawn backend ([cl-stack#1240](https://github.com/egao1980/cl-stack/issues/1240)). Contract: cl-stack [`docs/capabilities/ui.md`](https://github.com/egao1980/cl-stack/blob/main/docs/capabilities/ui.md), "UI5 as built". The demo uses exported API only.

The program is the front desk of a small library ([`src/desk.lisp`](src/desk.lisp)), an ordinary ui-protocol program. Nothing in it is there for accessibility but the mark that makes the password a secret. The other side is a client of UI Automation in a second process ([`client.ps1`](client.ps1)), which reads the window and acts on it as a screen reader does. **No screen reader takes part and nothing is spoken.** What only a person can do is [the check with Narrator](#a-persons-check-with-narrator).

[`ui-impeller-a11y.mp4`](ui-impeller-a11y.mp4) is the video. [`demo-output.txt`](demo-output.txt) is the last transcript: its first lines name the versions and where the systems came from, its last line counts the self-checks that failed. This repository's CI does not run this demo; it is run by hand.

## What it needs

- Windows x86-64 with a desktop session and a GPU driver that has an OpenGL ES 3 profile.
- PowerShell 7 (`pwsh`), [`cl-repo`](https://github.com/egao1980/cl-repository) and SBCL, on the path or in Roswell's folder (`~\.roswell`, there an `sbcl-bin`). The video also needs `ffmpeg`.
- The network for the first run: `cl-repo` fetches the published packages, the native libraries among them. If an older version resolves, delete `cl-repo.lock` in this folder and run again.

## Run

From this repository's folder:

```powershell
pwsh harness/ui-impeller-a11y/run.ps1 demo    # writes demo-output.txt
pwsh harness/ui-impeller-a11y/run.ps1 video   # writes ui-impeller-a11y.mp4
pwsh harness/ui-impeller-a11y/run.ps1 check   # opens the window for a person with Narrator
```

The exit code is 0 when every check held. The first run compiles the libraries, which takes some minutes.

**`demo` and `video` cannot take your focus.** A client of UI Automation can bring the window it acts on to the front. So the program and the client run on a private Windows desktop, which is never shown (`cl-stack-accesskit/desktop`). The process on your own desktop watches which window is in front there, during the run and for five seconds after. At the first window of the run it ends everything with an error. The client looks at its desktop's name first and refuses to start on any other.

## What the script shows

[`src/script.lisp`](src/script.lisp) and [`src/costs.lisp`](src/costs.lisp). The numbers are the transcript's.

| Step | In the video | What |
|------|------|------|
| - | | A client is refused on this desktop: `private-desktop-error`, `:not-private` |
| 0 | | Nobody has asked yet: the state is `:waiting`, no tree and no update is made, also not by 60 turns |
| 1 | 0:00 | The client walks the window: kind, name, value, states and place of each element. A button's place is where it is drawn |
| 2 | 0:03 | A row of the table is read as its cells, "Ada, 36". A row is chosen; for UI Automation it is a toggle, since AccessKit gives such a client no selection of rows |
| 3 | 0:07 | A text and a number are set, a box is ticked, a list is opened and an option chosen. The program hears the ordinary `:change` |
| 4 | 0:17 | A read-only field and a disabled button refuse, and the program hears nothing |
| 5 | 0:21 | The password with 0, 3 and 30 characters: the client reads its name, that it is a password and an empty value. No property it can ask for differs between them. It can set it |
| 6 | 0:28 | The note at the caret by character, word and line. The emoji is one character |
| 7 | 0:33 | A button opens a dialog. While it shows, the client sees only the dialog. Its button lends the book, and the client reads the result |
| 8 | 0:37 | What it cost: one whole tree, then at most one update a turn |
| 9 | | A tree that is none, with a child that is nowhere, is refused (`accesskit-invalid-tree`, `:missing-child`). The restart `continue` sends nothing, and the next update works. AccessKit itself would have ended the process |

The times of a turn in the transcript are medians of 60 turns that change one label. They contain the wait for the display, so they say that 60 frames a second hold with a client, not how little time the work takes.

## The video

39.5 seconds, 1980 by 960, 30 frames a second, 0.6 MB, H.264: the same script with the same checks. It is made of 19 stills, each shown for 1.5 to 3 seconds. The left part is the program's window, read back from the hidden window with `ui-capture` in the backend's `:frame-hook` and piped to `ffmpeg`. It is no picture of a desktop. The dark panel at the right is the client's side: what it reads of the element it is at, what it does, and what came of it. The demo draws that panel afterwards as a second program, so it is not in the window the client reads. The orange frame is the place the client was told for that element.

**The password always has eight marks in the video**, also when the field is empty, because `ui-capture` hides a secret and its length. A person at the screen sees one mark a character.

## A person's check with Narrator

```powershell
pwsh harness/ui-impeller-a11y/run.ps1 check
```

This opens the front desk as an ordinary window on your desktop, until you close it. It starts no client and no screen reader and changes no setting. It writes nothing you type anywhere. At the end it says whether a screen reader asked. `check -Hidden` tries the start and the end for three seconds with no window to see.

What should be heard follows from the kind, name, value and state the client read. **The exact words and their order depend on Narrator's settings and language.** Only the end of step 9 uses the Narrator key, which is Caps Lock or Insert. A keyboard with neither can do that part with the mouse.

1. Start Narrator with **Windows+Ctrl+Enter** and click the window's title bar. → "Library: front desk", window.
2. The table has the focus. Press ArrowDown and ArrowUp. → Each row as its cells: "Ada, 36", "Bob, 40", "Eve, 29", and whether it is on or off.
3. On "Bob, 40" press Space. → The row is on. Tab goes to "Card number": an edit field, read-only, "LX-2041".
4. Tab to "Note". Press ArrowRight a few times, Ctrl+ArrowRight, then ArrowDown. → Single characters, words, then the line "Likes maps and old atlases." The face in the first line is one step.
5. Tab to "Staff password" and type an invented one. → The name and that it is a password. **Never the characters.**
6. Tab to "Book" and type a title; it goes in front of "Emma". Tab to "Weeks" and press ArrowRight. → An edit field with its text; a slider and its number, 2, then 3.
7. Tab to "Remind by e-mail" and press Space. → A check box, off, then on.
8. Tab to "Bring back to". Press Space, ArrowDown, Enter. → A combo box, "Main desk", collapsed; expanded, the options by name; at the end "Night shelf".
9. Tab to "Lend" and press Enter. In the dialog Tab to "Lend it" and press Enter. → "Lend this book?" and its buttons, nothing from behind the dialog. Then hold Caps Lock and press ArrowRight or ArrowLeft until the line under the buttons, or, without that key, turn on Narrator's mouse mode in its settings and point at the line. → "Lent to Bob: …". On the way "Take back" is a button that is disabled.
10. Stop Narrator with **Windows+Ctrl+Enter** again and close the window. → The last line in the console says that a screen reader asked, with no error.

**Tried on 2026-12-27** by the owner, on Windows 11 with Narrator, in mouse mode and by keyboard: both worked. The steps were not ticked off one by one, and the owner's keyboard has no Narrator key, so moving with Caps Lock or Insert is not checked. NVDA and JAWS have not been tried.

## Known limits

- The client is no screen reader. It shows what Windows gives to one, not what one makes of it.
- What the client is not told, such as a name for the table's header row or a value for the note, which it therefore cannot set: [ui-backend-impeller#16](https://github.com/egao1980/ui-backend-impeller/issues/16).
- The window is not in front on the private desktop, so the client sees no element with the focus, and the pictures show no caret.
- The rest is in the [backend's README](https://github.com/egao1980/ui-backend-impeller#accessibility).
