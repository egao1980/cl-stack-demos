# Command strings to argv: process-protocol 0.12.0 and cl-stack-pathlib 0.17.0

`harness-demos-command-lines` turns command strings into argument lists the way the stack now does it, and runs one whose program path holds a space ([process-protocol#37](https://github.com/egao1980/process-protocol/issues/37), [cl-stack-pathlib#103](https://github.com/egao1980/cl-stack-pathlib/issues/103), first user [lisp-mcp#129](https://github.com/egao1980/lisp-mcp/issues/129)). Before this, callers split strings on spaces, so `C:/Program Files/Git/bin/sh.exe …` ran `C:/Program`.

Each run shows:

- `process-protocol:parse-command-line` with both grammars: `:posix` (quotes, backslash escapes, no `$` or glob expansion: it is not a shell) and `:windows` (the MSVC CRT rules, where a backslash not before a quote is a path character).
- `command-line-words`: each word's span in the input and whether it was quoted. An unquoted word's span is its text, which is what the program search builds on.
- An unterminated `:posix` quote: `command-line-syntax-error`, a `process-error`, at the opening quote. The report names the program, never the arguments (a token stays out of logs).
- `cl-stack-pathlib:resolve-command-line` on a memory filesystem: the CreateProcess search finds `/Program Files/Git/bin/sh.exe` where a split on spaces gives `/Program`; a quoted program is never searched.
- A real run through `process-protocol:run` (UIOP backend): on Windows Git's `C:/Program Files/Git/bin/sh.exe` (skipped when Git is not installed); elsewhere a script in a temporary `my tools/` directory.

[`demo-output.txt`](demo-output.txt) is the last run: 12 checks on SBCL 2.6.11, Windows 11.

## Run

```bash
cd harness/command-lines
L='(asdf:load-system "harness-demos-command-lines")'
R='(uiop:quit (if (harness-demos-command-lines:run-demos) 0 1))'
cl-repo run -- ros +Q run -- --eval "$L" --eval "$R" < /dev/null
```
