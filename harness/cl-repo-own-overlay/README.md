# cl-repo: a clean clone gets its own published natives (0.35.0)

`harness-demos-cl-repo-own-overlay` shows [cl-repository#506](https://github.com/egao1980/cl-repository/issues/506), shipped in cl-repo 0.35.0 ([PR #558](https://github.com/egao1980/cl-repository/pull/558)). A system with native libraries or cffi-grovel files used to need its natives built in the checkout before `cl-repo test` could start. Now `cl-repo sync` and `cl-repo test` copy the `native/` and `grovel-cache/` of the published version that matches the checkout's `.asd` `:version` into the checkout. Only files the checkout does not have are written, and they are listed in `.cl-repo-own-overlay.sexp`.

The subject is a fresh shallow clone of [cl-stack-snappy](https://github.com/egao1980/cl-stack-snappy) on a Mac with no snappy library installed. Every command is the installed `cl-repo`. [`demo-output.txt`](demo-output.txt) is the last run, on macOS arm64 with SBCL 2.6.11; home and temp paths are replaced by `~` and `<tmp>`, and the driver's own install and compile lines are left out. All 20 checks held, in about a minute.

## Run

```bash
cd harness/cl-repo-own-overlay
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-cl-repo-own-overlay")' \
  --eval '(uiop:quit (if (harness-demos-cl-repo-own-overlay:run-demos) 0 1))' > demo-output.txt 2>&1
```

Needs `git`, network access to GitHub and GHCR, and cl-repo 0.35.0 or later on `PATH`. The project loads `cl-repository-client` from the client's own tree.

## What each section shows

1. **`--no-own-overlay`**: the old behaviour. `cl-repo test` stops on `ASDF-NATIVE:NATIVE-LIBRARY-NOT-FOUND` for snappy.
2. **Default**: `cl-repo test` writes the three `native/libsnappy*.dylib` of the published 1.3.1.5, says so in a `; cl-repo:` line, and the 15 tests pass. The marker names the install it came from and the files. `git status` shows only the marker and `native/` (plus the re-locked `cl-repo.lock`). A second sync writes nothing.
3. **Files the checkout has stay**: a checkout `native/libsnappy.dylib` keeps its own bytes; only the two missing files are copied.
4. **Failure path**: the clone's `.asd` says `9.9.9`, which is not published. Sync warns `own-overlay-unavailable` (no published natives of 9.9.9) and goes on; nothing is written. There is no fallback to another version.
5. **Lisp API** (`cl-repository-client/own-overlay`): `own-overlay-wanted-p` on two `.asd` files; `supply-own-overlay` with an `:install` that finds nothing signals `own-overlay-unavailable`, whose readers name the system and version, and a `handler-bind` takes its `muffle-warning` restart; with the published tree as `:install` it copies `native/` and records it.

## Issues found

Review follow-ups on cl-repository: [#559](https://github.com/egao1980/cl-repository/issues/559) (denied system already installed is still used), [#560](https://github.com/egao1980/cl-repository/issues/560) (offline: two warnings), [#561](https://github.com/egao1980/cl-repository/issues/561) (`run` / `bundle` copy too), [#562](https://github.com/egao1980/cl-repository/issues/562) (marker not in the ignore template; section 2's `git status` shows it), [#563](https://github.com/egao1980/cl-repository/issues/563) (clean-ups).
