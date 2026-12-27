# collab-mcp demo: the collab tool over MCP, two machines

`harness-demos-collab-mcp` runs **collab-mcp 0.6.0** ([collab-mcp#22](https://github.com/egao1980/collab-mcp/issues/22), [collab-mcp#12](https://github.com/egao1980/collab-mcp/issues/12), [#10](https://github.com/egao1980/collab-mcp/issues/10), [#8](https://github.com/egao1980/collab-mcp/issues/8)) from GHCR. One server with no token stands in for the always-on host: it listens on 127.0.0.1 and on a second address (`::1`, through `:hosts` / `--host`) and admits one more Host name, `mini-me.local` (`:allow-hosts` / `--allow-host`), as LAN machines reach `http://NAME.local:PORT/mcp`. Two MCP clients share lanes, version reservations, a board and a work queue through one tool, `collab`, with an `op` argument: `mac` on loopback, `win` through `[::1]` with `Host: mini-me.local:PORT`. Without a token there is no principal: the host a caller states is taken as given, and anyone who can reach the port can read and write. The store is collab-protocol's memory store with a fixed clock, so the output is the same on every run. Code: [`src/demo.lisp`](src/demo.lisp). Last run: [`demo-output.txt`](demo-output.txt) (macOS arm64, SBCL 2.6.11, collab-mcp 0.5.0 from GHCR; port and pid shown as `PORT` / `PID`).

## Run

```bash
cd harness/collab-mcp
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-collab-mcp")' \
  --eval '(harness-demos-collab-mcp:run-demos)' > demo-output.txt 2>&1
```

No network beyond loopback (`127.0.0.1` and `::1`; IPv6 loopback must be on). A run takes a few seconds. `run-demos` returns `T` when all 50 checks pass. State files and the SQLite file of section 8 go in a temporary directory, removed at the end. Section 8 sends SIGTERM to the demo's own process to stop its `serve` thread, so run it from a shell, not inside an editor's image.

## What each section shows

1. **The server, no token.** `start-server :port 0 :hosts ("::1") :allow-hosts ("mini-me.local") :state-dir …` listens on `127.0.0.1` and `::1`, never all interfaces, and makes no token file; `server-status` finds it up through `/health`.
2. **hello.** `ops` lists the 26 ops. Both `hello`s report principal `null`: no token, no principal. `win` offers `GPU-Model`, a name the server does not know: it comes back as sent and is not interned (collab-mcp#8).
3. **Lanes and gap.** Lanes announced on both hosts, `who` by repo across hosts. `gap mac` is busy while a mac lane is `working`; after a `heartbeat` to `idle` the mac is idle (win's working lane does not count).
3b. **One lane, two items (0.3.0).** A lane that claimed two queue items has a record for each. `release` with `item` drops that one; the other claim stays (collab-protocol#11).
4. **Version reservations.** A second lane asking for a held version gets a tool error named `version-held`. The same call with `next: true` answers the refusal with the `take-next-version` restart and gets 0.3.0. `published` posts a board notice.
5. **Board and work queue.** A post on `lane:lane-w`, read back with a topic filter. A task whose text is Lisp code: a host whose offers do not fit gets nothing, the windows host takes it and gets the text back verbatim, and reports `pass`. The server never runs it.
5b. **The board for agents (0.6.0).** Two lanes on two hosts talk. `lane-m` asks `lane-w` a question, `lane-w` warns everyone, and 300 releases are published in between. `unread` tells a script that something waits; `inbox` gives each lane its own news in a few lines, the releases as one line. `reply-to` answers and closes the question, a newer notice with the same `key` takes the place of the warning, `message` shows who has read it. A post with line breaks, tags and an escape sequence is shown as one quoted line.
6. **Failure paths.** An unknown op (`reserv`) is a tool error that lists every op. A misspelt argument (`lnae`) is `bad-arguments` naming it, nothing released. A client sending `Host: evil.example` gets 403 as `mcp-protocol:mcp-error`, token or not; a `handler-bind` invokes the demo's `use-host` restart, which connects again as `mini-me.local:PORT`.
7. **Command line.** `(main '("status" …))` is 0 and prints the URL; an unknown command is usage error 2; after `stop-server`, `status` prints `down` and returns 3.
8. **serve --db and call, no token.** `serve --db <tmp>/collab.sqlite --port 0 --host ::1 --allow-host mini-me.local` runs in a thread, as launchd would run it. `call announce` and `call reserve` print the result JSON and exit 0, with no token file. A second client, `call list --url http://[::1]:PORT/mcp`, goes through the `--host` address. A second lane's `reserve` exits 4 with the `version-held` JSON on stdout; `next:=true` (a `key:=json` pair) takes the next version. `stop` from the server's own process refuses with exit 1 and keeps the state files. SIGTERM ends `serve` with 0; `call` with nothing running exits 3 with nothing on stdout. A second `serve` on the same file still has the lane and the reservation.
8b. **Delete ops (0.5.0).** On that SQLite store, `call delete-reservation repo=demo version=1.0.0` answers `{"deleted":true}` and another lane may then reserve 1.0.0. A scratch post goes with `delete-message cursor:=N` (`read` no longer has it; deleting it again answers `{"deleted":false}`), a scratch task with `delete-task id:=1`. `id=1` (a string) is refused with exit 4 and `bad-arguments`. The lane record stays.
