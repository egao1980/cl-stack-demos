# collab-mcp demo: the collab tool over MCP, two machines

`harness-demos-collab-mcp` runs **collab-mcp 0.3.0** ([collab-mcp#1](https://github.com/egao1980/collab-mcp/issues/1), [#5](https://github.com/egao1980/collab-mcp/pull/5), [#6](https://github.com/egao1980/collab-mcp/issues/6)) from GHCR. One server on loopback with a token file stands in for the always-on host. Two MCP clients, `mac` and `win`, each with its own bearer token, share lanes, version reservations, a board and a work queue through one tool, `collab`, with an `op` argument. The store is collab-protocol's memory store with a fixed clock, so the output is the same on every run. Code: [`src/demo.lisp`](src/demo.lisp). Last run: [`demo-output.txt`](demo-output.txt) (macOS arm64, SBCL 2.6.11, collab-mcp 0.3.0 from GHCR; port and pid shown as `PORT` / `PID`).

## Run

```bash
cd harness/collab-mcp
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-collab-mcp")' \
  --eval '(harness-demos-collab-mcp:run-demos)' > demo-output.txt 2>&1
```

No network beyond loopback. A run takes a few seconds. `run-demos` returns `T` when all 32 checks pass. State files and the SQLite file of section 8 go in a temporary directory, removed at the end. Section 8 sends SIGTERM to the demo's own process to stop its `serve` thread, so run it from a shell, not inside an editor's image.

## What each section shows

1. **Tokens and the server.** `ensure-token-file` creates a missing file with one 64-hex token for principal `local`, and reads it back unchanged the second time. A `TOKEN PRINCIPAL` file with two machines; `start-server :port 0 :token-file … :state-dir …` on loopback; `server-status` finds it up through `/health`.
2. **hello.** `ops` lists the 20 ops. Each machine's `hello` reports its token's principal.
3. **Lanes and gap.** Lanes announced on both hosts, `who` by repo across hosts. `gap mac` is busy while a mac lane is `working`; after a `heartbeat` to `idle` the mac is idle (win's working lane does not count).
3b. **One lane, two items (0.3.0).** A lane that claimed two queue items has a record for each. `release` with `item` drops that one; the other claim stays (collab-protocol#11).
4. **Version reservations.** A second lane asking for a held version gets a tool error named `version-held`. The same call with `next: true` answers the refusal with the `take-next-version` restart and gets 0.3.0. `published` posts a board notice.
5. **Board and work queue.** A post on `lane:lane-w`, read back with a topic filter. A task whose text is Lisp code: a host whose offers do not fit gets nothing, the windows host takes it and gets the text back verbatim, and reports `pass`. The server never runs it.
6. **Failure paths.** An unknown op (`reserv`) is a tool error that lists every op. A misspelt argument (`lnae`) is `bad-arguments` naming it, nothing released. A client with no token gets 401 as `mcp-protocol:mcp-error`; a `handler-bind` invokes the demo's `use-token` restart, which connects again as `win`.
7. **Command line.** `(main '("status" …))` is 0 and prints the URL; an unknown command is usage error 2; after `stop-server`, `status` prints `down` and returns 3.
8. **serve --db and call (0.2.0).** `serve --db <tmp>/collab.sqlite --port 0` runs in a thread, as launchd would run it. `call announce` and `call reserve` print the result JSON and exit 0. A second lane's `reserve` exits 4 with the `version-held` JSON on stdout; `next:=true` (a `key:=json` pair) takes the next version. `stop` from the server's own process refuses with exit 1 and keeps the state files. SIGTERM ends `serve` with 0; `call` with nothing running exits 3 with nothing on stdout. A second `serve` on the same file still has the lane and the reservation.
