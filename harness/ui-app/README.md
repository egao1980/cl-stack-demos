# ui-app: one application on every UI backend, recorded, with an agent driving it

A small ticket desk written once against `ui-protocol` and run on the headless, terminal (`ui-backend-tui`), web page (`ui-backend-webview`) and native widget (`ui-backend-iup`) backends. The same session is played on each through `ui-act`, compared step by step with a headless twin, and recorded. Then an agent does a piece of work at the desk through two tools: first a scripted list of tool calls, then Claude.

## What it shows

- **One view tree.** `ui-view` in [`src/desk.lisp`](src/desk.lisp) is the only layout. The two places that depend on what a view can show are `choose` nodes:
  - `tickets`: a table, or a board with one card per person;
  - `confirm`: a modal dialog, or a card in the page.
- **Datalog decides.** The desk's own rules (`*desk-rules*`, logic-protocol) say who has capacity, which ticket is urgent, which buttons are enabled and what the hint says. The run's view rules (`*desk-view-rules*`) pick each alternative from facts: what the view says of itself (`:surface`, `:width`, `:dialogs`) and what the person asked for (the `Layout` select, a program fact).
- **Backends differ only in their facts** (`*backend-facts*` in [`src/stages.lisp`](src/stages.lisp)):

  | Backend | Facts | Tickets | Confirm |
  |---|---|---|---|
  | headless | none | table, also when the board is asked for | card in the page |
  | terminal | cells, 76 wide, modal dialogs | table, also when the board is asked for | dialog |
  | web page | pixels, 1000 wide, modal dialogs | board from the start | dialog |
  | native | pixels, 640 wide, modal dialogs | table, then board when asked | dialog |

- **A second view class.** `:wallboard` is a read-only tree of the same model, pushed to a view through an in-process transport.
- **An agent under a policy.** The agent's access is a `policy-protocol` policy: everything is permitted, the form's Delete button is asked of a person first. The desk's capacity rule answers the agent as it answers a person.
- **The same desk over MCP** ([`src/mcp.lisp`](src/mcp.lisp)). lisp-mcp runs as a server over stdio and spawns an image; the image loads this system and serves the desk as a web page (`serve-desk`). From then on the demo is only an MCP client and uses the server's `ui` tools:
  - `ui-list` names the run, `ui-tree` prints it, a line of `ui-find` starts with the path the next call takes, `ui-act` acts and answers with what changed;
  - the policy's question about the delete arrives as an MCP input request (`elicitation/create`), which the client's person accepts; the server cannot approve on its own;
  - the Claude run gives the model `ui-tree`, `ui-find` and `ui-act` with the descriptions and input schemas the server lists, so nothing about the tools is written in the demo.

## Run it

Needs SBCL and `cl-repo`. The recorded run also needs Chrome or Chromium and `ffmpeg`; without them the films are skipped and the checks still run. The Claude section needs `ANTHROPIC_API_KEY` and is skipped without it. Window capture of the native backend is macOS only. The MCP sections need Roswell: lisp-mcp spawns the desk's image with `ros run`.

```sh
cl-repo sync
cl-repo run -- sbcl --non-interactive --no-userinit --eval "(require :asdf)" \
  --eval "(asdf:load-system :harness-demos-ui-app)" --eval "(harness-demos-ui-app:main)"
```

`main` takes the backend as its argument. With `tui`, `iup` or `webview` the desk runs for you on that backend until you close it; with `record`, the default, every backend is played and recorded:

```sh
cl-repo run -- sbcl --no-userinit --eval "(require :asdf)" \
  --eval "(asdf:load-system :harness-demos-ui-app)" \
  --eval "(harness-demos-ui-app:main '(\"webview\"))"
```

`main` exits with 0 when every check held. [`demo-output.txt`](demo-output.txt) is the captured output of the recorded run (the lines before the first banner, compiler output, are cut).

## Recordings

In [`recordings/`](recordings/): open `index.html` for the films side by side.

| File | What |
|---|---|
| `headless.txt` | The tree as an agent reads it, after each step |
| `tui.txt`, `tui.mp4` | The terminal screen after each step; the film draws each screen in headless Chrome |
| `webview.mp4` | The webview backend's page, filmed in headless Chrome (`browser-protocol/record`) |
| `iup.mp4` | The native window after each step, captured by window number (`screencapture -l`), so only that window is in the frame |
| `agent-scripted.mp4` | Two panes: the desk, and beside it the agent's transcript (the goal, each tool call, the desk's answer, the person's approval) while the scripted tool calls run |
| `agent-claude.mp4` | The same two panes while Claude works, ending with its last sentence |
| `mcp-scripted.mp4` | The desk served from the image lisp-mcp spawned, and beside it each MCP `tools/call` with the server's answer, the input request and the person's answer |
| `mcp-claude.mp4` | The same while Claude works through the server's tools |

The web films show canvas-protocol's default theme (0.9.1). The transcript pane is put into the desk's own page by the film's browser, outside the element the run's commits replace, and is drawn with the theme's custom properties.

The Claude runs are not deterministic: its tool calls and its last sentence differ between runs. The checks are on the outcome (ticket #4 resolved with an assignee, ticket #6 deleted, the person asked once).

## What the demo ran into

- ui-backend-iup#7 (fixed in 0.1.1): text fields five columns wide, a window that did not grow with its content.
- ui-backend-iup#10: the window now grows past the screen (860 points high on an 832 point screen). The frames are complete because the capture is by window number, not of the screen.
- ui-backend-webview#10: an alert is a section at the end of the page, not a modal dialog. Since canvas-protocol 0.9.1 the default theme shows it centred over a shaded page; it still takes no focus and has a third "Close" button.
- The webview backend's page cannot be framed by another page, so the agent films add their transcript pane to the desk's page.
- cl-stack-webview#4: the published macOS helper has no execute bit, so the films use `:browser` mode and headless Chrome.
- The IUP backend has no `:capture`, so the native frames come from the system's `screencapture`.
