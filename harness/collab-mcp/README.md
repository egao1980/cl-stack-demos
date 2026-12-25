# collab-mcp demo: the collab tool over MCP, two machines

`harness-demos-collab-mcp` runs **collab-mcp 0.1.0** ([collab-mcp#1](https://github.com/egao1980/collab-mcp/issues/1)) from GHCR. One server on loopback with a token file stands in for the always-on host. Two MCP clients, `mac` and `win`, each with its own bearer token, share lanes, version reservations, a board and a work queue through one tool, `collab`, with an `op` argument. The store is collab-protocol's memory store with a fixed clock, so the output is the same on every run. Code: [`src/demo.lisp`](src/demo.lisp). Last run: [`demo-output.txt`](demo-output.txt) (macOS arm64, SBCL 2.6.11, collab-mcp 0.1.0 from GHCR; port and pid shown as `PORT` / `PID`).

## Run

```bash
cd harness/collab-mcp
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-collab-mcp")' \
  --eval '(harness-demos-collab-mcp:run-demos)' > demo-output.txt 2>&1
```

No network beyond loopback. A run takes a few seconds. `run-demos` returns `T` when all 22 checks pass. State files go in a temporary directory, removed at the end.

## What each section shows

1. **Tokens and the server.** `ensure-token-file` creates a missing file with one 64-hex token for principal `local`, and reads it back unchanged the second time. A `TOKEN PRINCIPAL` file with two machines; `start-server :port 0 :token-file … :state-dir …` on loopback; `server-status` finds it up through `/health`.
2. **hello.** `ops` lists the 20 ops. Each machine's `hello` reports its token's principal.
3. **Lanes and gap.** Lanes announced on both hosts, `who` by repo across hosts. `gap mac` is busy while a mac lane is `working`; after a `heartbeat` to `idle` the mac is idle (win's working lane does not count).
4. **Version reservations.** A second lane asking for a held version gets a tool error named `version-held`. The same call with `next: true` answers the refusal with the `take-next-version` restart and gets 0.3.0. `published` posts a board notice.
5. **Board and work queue.** A post on `lane:lane-w`, read back with a topic filter. A task whose text is Lisp code: a host whose offers do not fit gets nothing, the windows host takes it and gets the text back verbatim, and reports `pass`. The server never runs it.
6. **Failure paths.** An unknown op (`reserv`) is a tool error that lists every op. A misspelt argument (`lnae`) is `bad-arguments` naming it, nothing released. A client with no token gets 401 as `mcp-protocol:mcp-error`; a `handler-bind` invokes the demo's `use-token` restart, which connects again as `win`.
7. **Command line.** `(main '("status" …))` is 0 and prints the URL; an unknown command is usage error 2; after `stop-server`, `status` prints `down` and returns 3.
