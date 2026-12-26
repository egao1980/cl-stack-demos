# ui-impeller-text demo: typing, two directions, compositions and undo in drawn fields

`harness-demos-ui-impeller-text` runs the text input of **ui-backend-impeller 0.2.0**, the [ui-protocol](https://github.com/egao1980/ui-protocol) backend that draws every widget itself in an SDL3 window. It is slice UI4 of the self-drawn backend ([cl-stack#1239](https://github.com/egao1980/cl-stack/issues/1239)). Contract: cl-stack [`docs/capabilities/ui.md`](https://github.com/egao1980/cl-stack/blob/main/docs/capabilities/ui.md), "UI4 contract (text input)". The demo uses exported API only.

It is an area of its own because [`ui-impeller-widgets`](../ui-impeller-widgets/) shows another slice (UI3: the widgets, an agent, no typing) with its own script and video. This one also has a part that only a person can do: [the check](#a-persons-check) with a real input method.

**The composition in the demo and in the video is scripted.** The script puts SDL's editing events into the queue of its own window. No input method takes part, so neither shows that one works, and the system's list of candidates is not in the picture.

[`ui-impeller-text.mp4`](ui-impeller-text.mp4) is the video. [`demo-output.txt`](demo-output.txt) is the last transcript; its first lines name the versions, and its last line counts the self-checks that failed. This repository's CI does not run this demo; it is run by hand.

## What it needs

- Windows x86-64: the only overlay of cl-stack-sdl3 and cl-stack-impeller so far.
- A GPU driver with an OpenGL ES 3 profile, and a desktop session.
- PowerShell 7, [`cl-repo`](https://github.com/egao1980/cl-repository) and SBCL, on the path or in Roswell's folder (`~\.roswell`, there an `sbcl-bin`). The video also needs `ffmpeg`.
- The network for the first run: `cl-repo` fetches the published packages, SDL3 and Impeller among them. No other checkout is needed.

The committed transcript and video were made with ui-backend-impeller 0.2.0, ui-protocol 0.16.0, cl-stack-sdl3 3.4.22.3 and cl-stack-impeller 1.4.0.1 from those packages, on SBCL 2.6.11. If an older version resolves, delete `cl-repo.lock` in this folder and run again.

## Run

From this repository's folder:

```powershell
pwsh harness/ui-impeller-text/run.ps1 demo    # writes demo-output.txt
pwsh harness/ui-impeller-text/run.ps1 video   # writes ui-impeller-text.mp4
pwsh harness/ui-impeller-text/run.ps1 check   # opens a window for a person
```

The exit code is 0 when every check held. The first run compiles the libraries, which takes some minutes and prints many compiler notes.

`demo` and `video` keep their window hidden: nothing appears on the desktop and the focus stays where it is. Their keys go into the window's own SDL queue ([`src/queue.lisp`](src/queue.lisp)), never to the system. What they cut and copy goes to a clipboard of their own, a subclass of the backend's host ([`src/stage.lisp`](src/stage.lisp)); the machine's clipboard is not touched.

## What the script shows

The application is the order form of a print shop ([`src/order.lisp`](src/order.lisp)), an ordinary ui-protocol program that hears whole values. At its right it lists what it hears. The script is [`src/script.lisp`](src/script.lisp). In the transcript `|` is the caret and `^` the other end of a selection.

| From | What |
|------|------|
| 0:00 | Typing and Backspace. A letter comes as a key and as a text, and is entered once |
| 0:02 | A word selected with Ctrl+Shift+ArrowLeft and typed over; another with a double click, cut and pasted |
| 0:06 | The caret moved by word, a word put in |
| 0:08 | A Hebrew line with Latin and digits. It starts at the right; twelve times ArrowLeft and twelve times ArrowRight take the same way on screen. From 0:12, a selection across both directions, which has two parts. Then Arabic |
| 0:15 | A scripted Japanese composition: kana, two clauses, another candidate for the second, commit. The program hears one `:change`. Then one that is given up, and the program hears nothing |
| 0:22 | `Ctrl+ж`, bound to "delete a word" by one rule in `order-rules`; Ctrl+Z |
| 0:23 | The reference: the program answers with capitals. One undo takes back the typing and the answer |
| 0:27 | An amount that is no number, then ArrowUp; a combobox that filters its cities |
| 0:31 | The access code, a secret |
| 0:33 | An agent on another thread ([`src/agent.lisp`](src/agent.lisp)) reads the form and sets the amount. A policy refuses it the access code (`ui-not-actionable`, `:denied`) and asks before it saves (`ui-action-needs-approval`, answered with the restart `approve`). Ctrl+Z takes back what it set |

**The secret.** The screen has one mark a character, a capture has always eight, also for an empty field, and shows no caret there. `ui-node-props` and `ui-tree` say `:redacted`, a composition in the field too, and Ctrl+C and Ctrl+X take nothing out. The video is made of captures, so it shows eight marks from the first frame; the transcript has the count of the screen's.

**The chord.** With SDL's default settings a key of a Cyrillic layout is reported under its Latin name, so that Ctrl+C works there. A real keyboard therefore does not send `Ctrl+ж`; the script does.

**The agent and the caret.** The agent here sets a whole value. It places no caret and selects nothing.

## The video

[`ui-impeller-text.mp4`](ui-impeller-text.mp4) is 39 seconds and 0.9 MB, 1200 by 800 at 30 frames per second, the same script with the same checks. Each frame is read back from the hidden window with `ui-capture` in the backend's `:frame-hook` and piped to `ffmpeg`: no screen capture and no file in between. The line at the top says what is happening. The pointer is drawn into the frames afterwards; it turns blue while its button is down.

## A person's check

```powershell
pwsh harness/ui-impeller-text/run.ps1 check
```

This opens a normal window with a field of one line, an area, a password field and an event log. Type with your own keyboard and input method, and close the window to end. The program changes no setting and chooses no input language. It writes nothing you type to a file or to the console, and its log has counts only. Ctrl+C and Ctrl+X in the window use your real clipboard, as in any program. Use an invented password. **Clear the log** starts the count again. `check -Hidden` tries the start and the end for three seconds with no window to see.

Steps 1 to 7 are for a Japanese or Chinese input method. **[any]** steps need none: with a European or Cyrillic layout only, do 8, 9 and 10.

1. In *Several lines*, type a word and do not commit it yet. → It shows at the caret, underlined, and nowhere else. The log stays as it was.
2. Convert it with Space and, if there are several clauses, go from one to the next. → The clause being converted has a thicker line.
3. Look at the list of candidates. Try it again after typing enough lines to scroll, after moving the window, and on a second display with another scale if you have one. → It opens at the caret each time.
4. While composing, press Backspace, the arrows and Enter. → They act in the input method, not on the text around it. The commit gives exactly one new line in the log, and the text stands there once.
5. Compose again and press Escape until the composition is gone. → The field is as before. The log has no new line.
6. Compose, then click into *One line*. Compose there, commit, press Tab. Compose once more and bring another program's window to the front, then come back. → No text is there twice and none is lost.
7. In *Password*, try to compose. → No composition opens, or it shows only marks.
8. **[any]** Press Windows and the full stop and choose an emoji, best a family or a flag. → It is entered once. One Backspace takes it away whole.
9. **[any; European layout]** Type a letter with a dead key (´ then e) and one with AltGr (€ or @). → Each is entered once: é, €. The log has one line for each.
10. **[any; Cyrillic layout, or your own]** Type two words. Then Ctrl with the keys of C, X, V and Z: copy, cut, paste and undo a selected word. → Each does what it says, also with the Cyrillic layout active, and no letter is entered.

Until somebody has done this with a real input method, that part of the slice is open.

## Known limits

- The selection's colour is faint in the light theme. The caption says when there is one.
