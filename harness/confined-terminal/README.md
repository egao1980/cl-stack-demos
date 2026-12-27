# A sandboxed command and its own terminal

`harness-demos-confined-terminal` shows **pty-protocol 0.2.0** (`open-pty`, `pty-start`), **pty-backend-native 0.3.0**, **compute-protocol 0.7.0** (`confine-command :terminal`) and **agent-tools 0.8.1** ([agent-tools#26](https://github.com/egao1980/agent-tools/issues/26)).

An agent's shell command runs under Seatbelt. Before, a command on a pty could not open `/dev/tty`, so anything that asks the terminal (a password prompt, `stty size < /dev/tty`, a pager) failed. Now it may open its own terminal, and no other one.

Code: [`src/demo.lisp`](src/demo.lisp). [`demo-output.txt`](demo-output.txt) is the last run, on the published packages.

## Run

```bash
cd harness/confined-terminal
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-confined-terminal")' \
  --eval '(harness-demos-confined-terminal:run-demos)' 2>/dev/null
```

Part 1 runs on macOS and Linux. Parts 2 and 3 need Seatbelt, so macOS.

## What it shows

1. **A pty before its child.** `open-pty` gives a terminal with a name. Reading signals `pty-not-started-error` until `pty-start` runs a command on it. The child's `tty` is that name.
2. **The pty executor.** The sandbox is built with the name of the pty made for this command. Writing to `/dev/tty` and `stty size < /dev/tty` work. Another terminal of the same user is refused.
3. **The process executor.** There is no pty, so no terminal is open to the command.

Every expected value is checked; the last line counts mismatches.
