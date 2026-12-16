# Files and processes demo: safe writes, snapshots, change journals, git and jj

`harness-demos-fs` loads its packages from GHCR and runs the demos below. [`demo-output.txt`](demo-output.txt) is the output of the last run. The packages and versions are in [PACKAGES.md](../PACKAGES.md).

## Run

```bash
cd harness/fs
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-fs")' \
  --eval '(harness-demos-fs:run-demos)' > demo-output.txt 2>&1
```

## What it shows

- **fs** — ranged reads, compare-and-swap writes with restarts, `.gitignore` walk / grep, content-addressed snapshots and restore, a sandboxed area seeing an external shell edit and committing past a conflict; binary process output, env merge vs replace, octet streams, timeouts; the git backend (commits, refs, diffs, a working copy whose drift is captured without touching the worktree or index, a read-only revision filesystem) and the jj backend (change ids across rewrites, as-of via the operation log, conflicted revisions).
  - **Demo 5, cl-stack-pathlib 0.6.1** — fnmatch globs (`?`, `[0-9]`, `[!0-9]`, escaped `\[x\]`, `**`, `rglob`) giving the same results on the local and the memory filesystem, `match-p`; probes on a file, a directory, links to each, a dangling link and a link cycle (`stat(2)` vs `lstat(2)` views, `symlink-loop` as a `path-error`). The `rglob` checks in Demo 1 now pass (cl-stack-pathlib#28 fixed in 0.6.0).
  - **Demo 6, process-protocol 0.4.0** — `supports-p`, `process-pid`; a shell whose background child (the grandchild) survives a plain `kill` but is stopped by `:process-group t` + `kill :tree t` (both in the shell's process group, checked with `ps -o pgid=`); `run :process-group t :timeout 1` whose grandchild never writes its marker; `kill :tree t` on a handle without a group signalling `process-group-error` with a `continue` restart.
  - **Demo 7, cl-stack-pathlib 0.9.0 change journals (R4b)** ([`src/journal-demo.lisp`](src/journal-demo.lisp)) — fs-backend-darwin 0.1.0 and fs-backend-linux 0.1.0 load and register on every OS, so `watch-mechanisms` lists `:fsevents :inotify :poll` everywhere and `:auto` picks `:fsevents` on macOS, `:inotify` on Linux and `:poll` on Windows (the other mechanism signals `unsupported-operation`); close is idempotent and a drain after close signals `journal-error`. A watched tree edited by pathlib, `rename-file` across directories, a delete, a new nested directory and a child `sh` (process-protocol) gives one drain with exactly the touched relative paths and `complete-p` T (an untouched sibling stays out; the next drain is `(nil t)`). An area with `:journal :auto` over 2000 files, three rounds of five edits: `fs-area-changes` is EQUAL to `:rescan t` after every call (the law), with both timings printed next to the mechanism's idle drain floor (FSEvents 0.1.0 waits ≈ 50 ms per drain, so on macOS the journal call is ≈ 50 ms + a few ms of narrowed re-examination against ≈ 70 ms of full rescan). Incomplete drains: `:poll` answers `(nil nil)` and its area falls back to the full rescan; an overflow injected through the backend's test hook (FSEvents MustScanSubDirs, inotify `IN_Q_OVERFLOW`) gives one `(nil nil)` drain, the same answer, then complete drains again. Last, `run-journal-suite` for the active mechanism (19 steps on macOS and Linux, including the 2000-file burst and the child-process step). Any law break fails the demo. The end of `fs/demo-output.txt` has a Linux run of this demo (ci-base container, `:inotify`: no drain floor, so the journal call is ≈ 4 ms against ≈ 57 ms of full rescan).
