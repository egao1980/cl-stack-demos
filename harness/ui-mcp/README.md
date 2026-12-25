# lisp-mcp ui tools: an MCP client drives a UI

`harness-demos-ui-mcp` drives **lisp-mcp 0.25.0** ([egao1980/lisp-mcp#148](https://github.com/egao1980/lisp-mcp/issues/148)) over stdio, the way an MCP client does: a child SBCL runs lisp-mcp's `main`, the demo is the client. The server's `ui` tools are the MCP side of **ui-protocol 0.3.0** agent access: they read and drive the UI programs running in a connected image by key path, and the run's policy decides what the client may do. Brief: cl-stack [`docs/capabilities/ui.md`](https://github.com/egao1980/cl-stack/blob/main/docs/capabilities/ui.md), "Agent access".

Every line printed comes from the server. Everything is in [`src/demo.lisp`](src/demo.lisp); [`demo-output.txt`](demo-output.txt) is the last run (Windows, SBCL 2.6.11, the published lisp-mcp 0.25.0 with ui-protocol 0.4.0), from the version line on.

## Run

```bash
cd harness/ui-mcp
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require :asdf)' \
  --eval '(asdf:load-system :harness-demos-ui-mcp)' \
  --eval '(harness-demos-ui-mcp:run-demos)' > demo-output.txt 2>&1
```

SBCL, `cl-repo` and Roswell (`repl-spawn`'s default `ros +Q run`). The forms use keywords, so the same line works through `cl-repo.cmd` on Windows. About 40 s, no display, no model. `run-demos` returns `T` when every check passes.

## Setup

The demo spawns an image (`repl-spawn`), loads `ui-protocol/headless` and `ui-protocol/gallery` in it, and starts five headless runs of gallery programs: `counter` and `todo` (agent access `:act`), `clock` and `readonly` (the default, `:read`), and `guarded` (a policy: reading is free, a click on `+` asks a person, a click on `-` is forbidden). The ui tools are listed from the first call after ui-protocol is loaded.

A headless run belongs to the thread that made it, and an evaluation's thread ends with it. So each run gets a host thread that steps it and moves its virtual clock with real time ([ui-protocol#17](https://github.com/egao1980/ui-protocol/issues/17)).

## What each section shows

1. **Reading.** `ui-list` gives the runs with their backend, state and access. `ui-tree` gives the outline (ui-protocol's `ui-tree-text`), or one node as data with `verbose`. `ui-find` answers with key paths as JSON arrays, the form `ui-act` takes. With several live runs and no `run` argument the answer is a tool error that lists them.
2. **Acting and waiting.** `ui-act` clicks `+` and reports the commit: how many ops, which paths changed, and the changed subtrees. `ui-wait` returns when the clock shows a number two ticks ahead; a wait that cannot match is a tool error after its timeout.
3. **The resource.** The image clicks `+` itself (as a user or a timer would), and `lisp-ui://counter/tree` reads the new tree.
4. **Refusals are results.**
   - A read-only run: `ui-act` is a tool error with the reason word `denied` and `policy-explain`'s text. Nothing happens.
   - A policy that asks: the server sends an MCP input request (`elicitation/create`), the client shows the question to its person. `decline` is a tool error and nothing happens; `accept` runs the action. The server has no way to approve on its own.
   - A rule that forbids: denied, naming the rule, and nobody is asked.
   - A control that went away: the tool error says `missing`; the demo signals it as `TOOL-ERROR` and its handler takes a `FIND-AGAIN` restart, which looks the control up by name and acts on the path `ui-find` prints.

## Not shown

- **Subscription.** A subscriber of `lisp-ui://{run}/tree` gets `notifications/resources/updated` after every commit. lisp-mcp's own tests cover it; mcp-protocol 0.9.0's client has no call for `resources/subscribe`.
- **`ui-capture`.** See [`lisp-mcp-ui-capture/`](../lisp-mcp-ui-capture/) (lisp-mcp 0.32.0, [lisp-mcp#151](https://github.com/egao1980/lisp-mcp/issues/151)).
- **The caller's name.** The question says `lisp-mcp wants to…`: this client speaks the 2026-07-28 protocol, which has no `initialize`, so the server does not learn its name ([mcp-protocol#39](https://github.com/egao1980/mcp-protocol/issues/39)).
