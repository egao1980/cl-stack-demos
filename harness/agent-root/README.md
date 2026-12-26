# Agent root demo: file tools stay beneath their root, a hidden command asks

`harness-demos-agent-root` loads its packages from GHCR and runs the demos below. [`demo-output.txt`](demo-output.txt) is the output of the last run.

## Run

```bash
cd harness/agent-root
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-agent-root")' \
  --eval '(harness-demos-agent-root:run-demos)' > demo-output.txt 2>&1
```

## What it shows

- **Demo 1, cl-stack-pathlib 0.16.0:** `read-bytes-beneath` on a plain path, through an in-root link (with the resolved path), refused through a link out of the root and through `..` (`path-escape`); `iterdir-beneath` kinds; `write-text-beneath` with a compare-and-swap that loses, `content-hash-mismatch` and the `use-current` restart.
- **Demo 2, agent-tools 0.6.0:** `read`, `write` and `ls` where `src/` is swapped for a link to a directory outside the root after the path check and before the open (through the `*file-tool-access-hook*` seam, so it happens every time). Each call is refused with `path-outside-root`; the outside file is unchanged.

- **Demo 3, cl-stack-pathlib 0.18.0:** `write-text-beneath ... :check`. The check gets the resolved root-relative path: writing through the in-root link `ln -> a.txt` shows it `"a.txt"`. A check that refuses (it signals `write-not-allowed`) leaves the tree unchanged: no file and no `new/` directory. The same write again, with a handler taking the check's `continue` restart, goes through.
- **Demo 4, agent-tools 0.7.0 + ai-agent-protocol 0.24.0:** an agent run with a scripted model and the rules `("*" "*" :allow)`, `("*" "path:b.txt" :deny)`, over `a.txt`, `b.txt` and `ln -> a.txt`. Each invocation prints `agent-invocation-permission-resources`, the list the permission check saw. `read ln` works (`("path:ln" "path:a.txt")`); `read b.txt` is denied. Then `*file-tool-access-hook*` retargets `ln` to `b.txt` after the check and before the read or write: `read ln` and `write ln` fail with `agent-tools:path-changed-error` (a `tool-input-error`, readers `path-changed-error-checked` / `-reached`), nothing of `b.txt` is returned and neither file changes. The model's retry is checked against the current target (`"path:b.txt"`) and denied by the rule.
- **Demo 5, ai-agent-protocol 0.29.0:** the shell case. Rules `("bash" "*" :allow)` and `("bash" "program:rm" :deny)`, real `sh` commands in a temporary directory. `rm x.txt` is denied and `ls` runs. `sh -c 'rm x.txt'` hides the program, so the tool adds `"*"` to what it reports: the call asks, in both orders of the rules, and the question names the ban. Nobody answers, so the file stays; then an approval runs it.

Demos 1 and 2 need SBCL on macOS or Linux for the race-free walk over local symlinks; on Windows they are skipped (the local filesystem there has no symlinks). Demos 3 and 4 use cl-stack-pathlib's memory filesystem and run everywhere. Demo 5 needs `sh` and is skipped on Windows. The committed `demo-output.txt` is a macOS run and holds all five.
