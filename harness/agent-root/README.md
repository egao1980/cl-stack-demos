# Agent root demo: file tools stay beneath their root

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

Needs SBCL on macOS or Linux for the race-free walk. On other Lisps and Windows the tools refuse every symlink instead.
