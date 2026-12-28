# ui-commands: declared commands in a UI, for a person and an agent

A list of notes whose commands are declared once with [command-protocol](https://github.com/egao1980/command-protocol). `ui-protocol/commands` 0.29.0 makes the buttons, the palette, the forms and the agent's list of commands from the declarations, and the rules of [policy-protocol](https://github.com/egao1980/policy-protocol) decide who may run what. The terminal backend (ui-backend-tui) draws it; the system uses only nodes that every backend has.

**The film:** [`recordings/palette.mp4`](recordings/palette.mp4) (31 s). Amber captions are steps of the person at the keyboard, blue ones are steps of the agent.

**A second film:** [`recordings/filling-in.mp4`](recordings/filling-in.mp4) (19 s). A person types in a form, the agent tries to close it and to send it, and the text stays (ui-protocol 0.28.0).

Every value printed comes from the run, and the self-checks compare it with what is expected. [`demo-output.txt`](demo-output.txt) is the output of the last run. No console and no window is used.

## Read the code in this order

1. [`src/notes.lisp`](src/notes.lisp): the two rules, the four commands, the model and the program. The view names commands (`command-button`) and says nothing about when they are available.
2. [`src/script.lisp`](src/script.lisp): the person's keys and the agent's calls. The demo and the recorder play the same script. [`src/filling.lisp`](src/filling.lisp) is the second one, for section 7.
3. [`src/demo.lisp`](src/demo.lisp): the sections below. [`src/record.lisp`](src/record.lisp) makes the films.

## Run

```bash
cd harness/ui-commands
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require :asdf)' \
  --eval '(asdf:load-system :harness-demos-ui-commands)' \
  --eval '(harness-demos-ui-commands:main)' > demo-output.txt 2>&1
```

In PowerShell, on one line with `cl-repo.cmd`:

```powershell
cl-repo.cmd run -- sbcl --non-interactive --no-userinit --eval "(require :asdf)" --eval "(asdf:load-system :harness-demos-ui-commands)" --eval "(harness-demos-ui-commands:main)" > demo-output.txt 2>&1
```

`main` exits with 0 when no check failed. The films need a headless Chrome or Chromium, and ffmpeg:

```bash
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require :asdf)' \
  --eval '(asdf:load-system :harness-demos-ui-commands/record)' \
  --eval '(harness-demos-ui-commands.record:record)'
```

## What each section shows

1. **A palette from the keyboard, and an agent.**
   - Ctrl+K opens the palette, typing filters it, Enter runs the match. The title of the note is missing, so a form asks for it. A whole line, `add-note "Buy tea" :urgent t`, needs no form.
   - `#.(run-shell)` in the line is refused: the line is read as data.
   - The agent Bo adds a note. For `purge-notes`, which is destructive, the person is asked. Bo cannot answer that question itself.
   - The person locks the notes. The rule disables the buttons, and Bo is refused too.
   - `unlock-notes` has a secret argument. Typed into the line it is cut off, and the form has a secret field for it.
2. **What the agent may run or ask for.** `ui-commands` before a note exists, after one was added, and after the lock.
3. **Refusals.** Five calls of `ui-run-command` that are refused, each with a reason and a text and without the value.
4. **A failure path with its restarts.** The run's access policy asks before an agent writes: `ui-action-needs-approval` is signalled in the caller's thread. `deny` ends in `ui-command-refused`, `approve` lets this one call run.
5. **A rule is asked again only when a fact it reads changed.** Thirty-one letters in the palette, a commit each, ask nothing.
6. **The log.** One line per call: the run, the agent, the command and the outcome, no argument.
7. **A form a person is filling in.**
   - The person has typed "Call Zo" and not sent it. The agent's `:close` and `:submit` are refused with `:filling-in`, and the agent is not told what was typed.
   - `ui-act` asks before it refuses. With `deny` the form stays, with `approve` it closes and the text is gone.
   - The agent may close a form nobody has typed in, and the person can always close their own.

## What the demo found

- The terminal backend drew both buttons of an alert as focused, so a person did not see which one Enter presses: [ui-backend-tui#29](https://github.com/egao1980/ui-backend-tui/issues/29), closed since.
- A bare word in a line is read in lower case (`add-note Milk` adds "milk"); that is command-protocol's rule. Quote a text that has capitals.
