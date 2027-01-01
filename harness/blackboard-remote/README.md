# Two processes share one blackboard

`harness-demos-blackboard-remote` runs **blackboard-wire 0.2.0** ([blackboard-wire#4](https://github.com/egao1980/blackboard-wire/issues/4)) on blackboard-protocol 0.7.0 from GHCR. One process owns a board and serves its sections as an MCP tool; the other one has a remote board and uses the same functions as on a local one.

The demo starts the owner as a child process and talks to it over stdin and stdout (`mcp-backend-stdio`). [`src/owner.lisp`](src/owner.lisp) is the owner: the board, the `:decide` function, a gate on the board, an expert that reviews plans. [`src/member.lisp`](src/member.lisp) is the other process. Every result with a known answer is checked (11 checks). [`demo-output.txt`](demo-output.txt) is the output of the last run, on macOS arm64 with SBCL 2.6.11.

## Run

```bash
cd harness/blackboard-remote
cl-repo run -- sbcl --noinform --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-blackboard-remote")' \
  --eval '(uiop:quit (if (harness-demos-blackboard-remote:run-demos) 0 1))'
```

No server and no network after the packages are installed. The first run compiles the packages a second time, for the child. What the child prints is in `blackboard-remote-owner.log` in the temporary directory.

## What each section shows

1. **Two processes, one board.** The board's owner has another process id. The function `add-task` (a read, a write and an `update-sections` with a list of changes) runs on a local board and on the remote one, with the same result.
2. **An expert in the owner's process.** A plan written from here fires the owner's watcher, and its handler writes a review that is read from here.
3. **The owner decides (failure path).** The list does not show `:secret/token`. Reading it signals `wire-refused`, and so does a secret that does not exist; the `use-value` restart goes on with a stand-in. An update of three sections with one that is refused signals `section-write-refused`, names that one and writes nothing. The gate on the owner's own board refuses a plan that is no string, also when the write comes from here.
4. **What a remote board cannot do.** `update-sections` with a function and `watch` signal `wire-unsupported`.
5. **Any MCP client.** The same tool called with plain JSON, as a coding agent calls it: values are S-expression text. `#.(uiop:quit)` is refused and not evaluated.
