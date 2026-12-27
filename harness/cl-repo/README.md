# cl-repo client demos: 0.27.35 against 0.27.34, 0.27.38 against 0.27.37, 0.27.39 against 0.27.38

`harness-demos-cl-repo` runs the published cl-repo client the way a user runs it, before and after the fixes of [cl-repository#174](https://github.com/egao1980/cl-repository/pull/174). Release 0.27.35 has the fixes; 0.27.34 is the release before. Each command runs a client's own launcher (`roswell/cl-repo`) from its OCI-published tree, in a fresh `HOME` and against GHCR. The fresh `HOME` holds no install tree, no lock and no cl-repo configuration. Roswell's home is kept (`ROSWELL_HOME`), so Roswell's SBCL runs the clients.

The results of 0.27.35 are checked. The 0.27.34 runs are printed only, as the "before" picture. [`demo-output.txt`](demo-output.txt) is the output of the last run, on macOS arm64 (Roswell SBCL 2.4.11 for the clients, SBCL 2.6.9 for the demo image). Home and temp paths are replaced by `~` and `<tmp>`, and the client trees by `<clients>`. Compiler and download lines are left out of the listings. Everything is in [`src/demo.lisp`](src/demo.lisp).

## Try shell completion

Run `python3 harness/cl-repo/completion/demo.py` from the repository root with Bash and `cl-repo` on PATH. The [demo](completion/demo.py) generates all four scripts in a temporary directory. In a fresh Bash process it completes a version component and a lock filename. Your shell profile stays unchanged.

See [captured output](completion/demo-output.txt) and [cl-repository #383](https://github.com/egao1980/cl-repository/issues/383).

## Start from a saved image

Run `harness/cl-repo/saved-image/demo.sh` from the repository root on a POSIX host, with `cl-repo` 0.37.0 or later on PATH and SBCL as Roswell's default Lisp. The [demo](saved-image/demo.sh) points `CL_REPO_IMAGE_DIR` at a temporary root. The first `cl-repo --version` builds the saved image, and later runs start it. It times the image against `CL_REPO_IMAGE=0`, which loads the client from fasls as before. It also runs `cl-repo info`, shows a failing command, and damages the image so the launcher has to rebuild it once.

On macOS arm64: about 0.24 s from the image, about 1.0 s from fasls. See [captured output](saved-image/demo-output.txt) (the image root is `<tmp>`, home is `~`) and [cl-repository #535](https://github.com/egao1980/cl-repository/issues/535).

## Run the client on Miser

Run `harness/cl-repo/miser-host/demo.sh MISER` from the repository root with `cl-repo` 0.53.0 or later on PATH; `MISER` is the absolute path of a `miser` executable. The [demo](miser-host/demo.sh) sets `CL_REPO_HOST_LISP`, then syncs and tests a small project with the client on Miser and again on Roswell's Lisp, each in a temporary store. The test image is SBCL both times and the lock files are identical. A path with no executable gives a note and the client runs on Roswell's Lisp.

See [captured output](miser-host/demo-output.txt) and [cl-repository #630](https://github.com/egao1980/cl-repository/issues/630).

## Check a launcher before publishing

Run `python3 harness/cl-repo/launchers/demo.py` from the repository root on a POSIX host with `cl-repo` on PATH. The [demo](launchers/demo.py) creates an executable in a temporary directory. It checks the warning from `cl-repo lint`, the failure from `cl-repo lint --strict`, and the successful retry after adding a Windows launcher. It never publishes anything.

See [captured output](launchers/demo-output.txt) and [cl-repository #479](https://github.com/egao1980/cl-repository/issues/479).

## Refuse an argument the command would ignore

Run `python3 harness/cl-repo/arguments/demo.py` from the repository root with `cl-repo` 0.49.0 or later on PATH. The [demo](arguments/demo.py) passes a typo, another command's option, an option without its value, a surplus name, and `--lisp ccl-bin` as one shell word. Each exits 2 and names the closest valid option. Before 0.49.0 they were ignored, so the last one ran the suite on SBCL and looked like a CCL pass.

See [captured output](arguments/demo-output.txt) and [cl-repository #618](https://github.com/egao1980/cl-repository/issues/618).

## Load a private dependency tree in a fresh image

[The fresh image example](fresh-image/demo.lisp) starts with bordeaux-threads already loaded from the client tree. It installs the package and its dependencies in a separate store and requests them again. A new SBCL process uses the returned registry to load both bordeaux-threads and alexandria. It checks that both system definitions come from the new store.

Use an unpacked client with its dependencies in `CL_REPOSITORY_DEST`. Set `CL_REPOSITORY_CLIENT_DIR` to the directory containing `cl-repository-client.asd`. The demo fetches public packages and reads registry metadata even when the store is warm.

```sh
cd harness/cl-repo/fresh-image
XDG_DATA_HOME="$(mktemp -d)" ros +Q run -- --noinform --non-interactive --load demo.lisp
```

See [the recorded checks](fresh-image/demo-output.txt) and [cl-repository #339](https://github.com/egao1980/cl-repository/issues/339).

## Project test heap

[The heap demo](test-heap/harness-test-heap.asd) requests a 768 MB SBCL heap in its ASDF properties. Use a different launcher setting to check that the project controls the child image.

```sh
cd harness/cl-repo/test-heap
CL_REPO_DYNAMIC_SPACE_MB=1024 cl-repo test --system harness-test-heap
```

The test checks the runtime size against 805306368 bytes. See [captured output](test-heap/demo-output.txt) and [cl-repository #202](https://github.com/egao1980/cl-repository/issues/202).

## A child Lisp inherits the test image's setup

[The image-setup demo](image-setup/demo.lisp) runs under `cl-repo test` (client 0.40.0 or later). The test image exports `CL_REPO_IMAGE_SETUP`, a Lisp file with the image's registry, pinned tree and fasl settings. The demo starts a plain SBCL child with no init files and no cl-repo package, loads that file, and checks that the child finds the project and resolves alexandria to the same `.asd` and the same fasl path as the test image. The same child without the file finds neither. A missing file signals `no-image-setup` with a `use-value` restart.

```sh
cd harness/cl-repo/image-setup
cl-repo test
```

See [captured output](image-setup/demo-output.txt) and [cl-repository #527](https://github.com/egao1980/cl-repository/issues/527).

## Run

```bash
cd harness/cl-repo
./scripts/setup.sh        # the 0.27.34 and 0.27.35 clients into .clients/ (git-ignored)
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-cl-repo")' \
  --eval '(harness-demos-cl-repo:run-demos)' > demo-output.txt 2>&1
```

`scripts/setup.sh` installs each client with that release's own `setup-client.sh`, from its image `ghcr.io/egao1980/cl-repository/cl-repository-client:<version>`. It does not touch `~/.cl-repository-client` or `~/.local/bin/cl-repo`. It needs `oras`, `python3` and `curl`. Without the 0.27.34 tree, the "before" runs are skipped. `HARNESS_CL_REPO_CLIENTS` points at another directory of client trees. The demo needs network access to GHCR and takes several minutes, most of it in section 6. It is not in the `harness-demos` CI matrix. `run-demos` returns `NIL` when a check fails or a section stops on an error.

## What each section shows

1. **#166, `cl-repo ros` without Quicklisp.** `cl-repo ros -e … -q` prints whether the image has the `QL` package. With 0.27.34 it does: Roswell's default init loads Roswell's Quicklisp, so a system the project does not declare can load from there silently. 0.27.35 starts Roswell with `+Q`. A `-Q` from the user comes later on the command line, and Roswell's later option wins, so it turns Quicklisp back on.
2. **#163, a lock entry pinned by digest.** cl-utilities is published with a commit tag only ([cl-stack-systems#80](https://github.com/egao1980/cl-stack-systems/issues/80)), so `cl-repo install cl-utilities` installs it as `latest`. A project that depends on it is synced, and its `cl-repo.lock` is shown. Then a fresh machine (a new `HOME` with the project and the lock) runs `cl-repo sync --locked`. 0.27.34 writes `:index-digest ""` and `:registry ""`, and the fresh machine dies on `Not found …/manifests/latest`. 0.27.35 records the digest and the registry, and the fresh machine pulls cl-utilities by that digest.
3. **#165, a missing minimum.** The project needs csv-protocol 0.9.0 or later, and GHCR has older versions only. 0.27.34 installs csv-protocol's dependencies and then says `system csv-protocol is not in the registry`. 0.27.35 fails with `csv-protocol 0.9.0 or later is required; the registry has … (published versions: …)` and installs nothing.
4. **#167, the newest published version.** schema-protocol 0.2.0 is installed first, and then a project that depends on schema-protocol is synced with no lock. 0.27.34 locks the installed 0.2.0. 0.27.35 sees that a newer version is published, installs it and locks it, so two machines agree on one `.asd`.
5. **#170, a qlfile-only project.** The project is the single qlfile line `ql schema-protocol-json`, with no `.asd`. `cl-repo ros` loads schema-protocol-json. 0.27.34 installs the entry alone, so the load stops on `Component "schema-protocol" not found`. 0.27.35 installs and locks the entry's closure (closer-mop, schema-protocol, schema-protocol-json), and the load succeeds.
6. **#162, six images and one fasl root.** The project depends on dexador, which comes from the client's own tree because the client uses it too. After one sync, each round empties the fasl root (`$XDG_CACHE_HOME/common-lisp/`) and starts six `cl-repo ros` runs at once. Each run has two images: its client process compiles the client, dexador included, into that root, and then its project image loads dexador from it. A round counts the runs that printed `LOADED`, and the `; compiling file "…"` lines (SBCL's `*compile-verbose*` output) of all six runs, against the number of distinct files. 0.27.34 has no lock, so images lose loads to each other: UIOP's `compile-file*` deletes the fasl, renames its staging file over it and then takes its `truename`, and another image's delete lands in between. Images also compile files that another image is compiling at the same moment. In 0.27.35, each `compile-op` holds an exclusive `flock` on `<fasl>.lock` and each `load-op` holds a shared one. A compile that finds its fasl up to date once it holds the lock is skipped. The debugger releases the locks, so an image that sits in the debugger blocks no one. Expected result: every run loads, and each file is compiled once.

Not shown: #169. The fix removes a misleading "stays loaded from ~/.cl-repository-client" warning from the client's own sync. It can be seen only when a package in the client's tree is older than the newest published one, and the 0.27.35 tree is current. The cl-repository tests cover it (`issue-169-…` and the pin test). #168 needed no client change (cl-repository#109 fixed it). The stale labels on GHCR are tracked in [cl-repository#183](https://github.com/egao1980/cl-repository/issues/183).

## Issues found

- [cl-repository#179](https://github.com/egao1980/cl-repository/issues/179): after #167, a sync over an all-installed closure lists every package's tags, so with no registry reachable it waits minutes before it keeps the installed versions. It ships in 0.27.35 and is fixed in 0.27.38: see [Offline sync and `--version`](#offline-sync-and---version-02738-against-02737) below.
- [cl-repository#182](https://github.com/egao1980/cl-repository/issues/182): with #167, a project image can recompile a client-tree fasl against a newer dependency from the install tree. It is open.
- [cl-repository#172](https://github.com/egao1980/cl-repository/issues/172) and [#173](https://github.com/egao1980/cl-repository/issues/173) are the remaining follow-ups: client-tree systems are not locked, and the fasl lock covers only SBCL off Windows.

## Offline sync and `--version`: 0.27.38 against 0.27.37

`run-offline-demos` ([`src/offline.lisp`](src/offline.lisp)) compares two published clients with the registry unreachable. 0.27.37 is the release before the fix of [cl-repository#179](https://github.com/egao1980/cl-repository/issues/179) and [#189](https://github.com/egao1980/cl-repository/issues/189). 0.27.38 has the fix ([cl-repository#191](https://github.com/egao1980/cl-repository/pull/191)). Both are the OCI-published clients, installed by `scripts/setup.sh 0.27.37 0.27.38` into `.clients/`, not clients built from a checkout. Each command runs a client's own launcher in a fresh `HOME`, as in the sections above, so every dependency of dexador comes from the client's own tree.

Offline means one of three things, and none of them touches the machine's network:
- `HTTPS_PROXY=http://127.0.0.1:9`, a loopback port where nothing listens, so every connection is refused;
- `--registry http://127.0.0.1:9`, a dead registry configured before GHCR;
- `HTTPS_PROXY=http://192.0.2.1:9`, a TEST-NET-1 address that answers nothing.

`CL_REPO_TRACE_HTTP` counts the requests that went out. A run is stopped after 600 s; the 0.27.37 black-hole run is stopped after 180 s. The 0.27.38 results are checked. [`offline-output.txt`](offline-output.txt) is the last run, on macOS arm64. The demo was driven by `cl-repo run` with the published 0.27.38 from `.clients/` in a fresh `HOME`, and the driver's own install and compile lines are left out. It took 19 minutes, nearly all of it in the 0.27.37 runs. All 19 checks held.

```bash
cd harness/cl-repo
./scripts/setup.sh 0.27.37 0.27.38
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-cl-repo")' \
  --eval '(harness-demos-cl-repo:run-offline-demos)' > offline-output.txt 2>&1
```

| Section | 0.27.37 | 0.27.38 |
|---|---|---|
| `cl-repo --version` | `Unknown command: --version`, the usage, exit 1 | `cl-repo 0.27.38 (<clients>/0.27.38/cl-oci-0.27.38/)` |
| offline (refused), `demo179a` on dexador, `sync --no-lock` | 218.9 s, 154 requests | 1.2 s, 8 requests |
| dead `--registry` beside GHCR | 424.1 s, 360 requests, 30 log lines for the dead registry | 2.6 s, 94 requests, 1 log line |
| black-holed proxy | stopped after 180 s, still waiting | 11.3 s: one 10 s connect timeout |
| offline, parse-number not installed (no lock) | 240.1 s, then `could not look up or pull parse-number` | 1.2 s, the same error, which says `Registry https://ghcr.io is unreachable` |
| offline, current `cl-repo.lock`, all installed | 1.0 s, 0 requests | 1.0 s, 0 requests |
| offline, current lock, parse-number not installed | 8.1 s, `Network failure: … failed after 4 attempts` | 1.1 s, `parse-number 1.8 (cl-repo.lock) is not installed, and https://ghcr.io could not be asked for it` |

The 8 offline requests of 0.27.38 are the first wave of the tag-list batch (8 in flight), sent before the first failure comes back. The other 22 packages' requests are not sent: a registry that has not answered gets one attempt, and once that fails, requests to it fail at once for 60 s.

## `V=$(cl-repo --version)` on an empty fasl root: 0.27.39 against 0.27.38

`run-stdout-demos` ([`src/stdout.lisp`](src/stdout.lisp)) runs what a script runs, `V=$(cl-repo --version)` in `/bin/sh`, with two published clients. 0.27.38 is the release before the fixes of [cl-repository#194](https://github.com/egao1980/cl-repository/issues/194) and [#193](https://github.com/egao1980/cl-repository/issues/193). 0.27.39 has them ([cl-repository#195](https://github.com/egao1980/cl-repository/pull/195)). Both are installed by `scripts/setup.sh 0.27.38 0.27.39` into `.clients/`. Each run gets a fresh `HOME`, and the shell sends the client's stderr to a file. An empty fasl root (`XDG_CACHE_HOME`) makes the client compile itself and its dependencies, as on the first run after an upgrade or on a CI runner without a fasl cache. Then the client runs again over the same root.

The 0.27.39 results are checked. [`stdout-output.txt`](stdout-output.txt) is the last run, on macOS arm64. The demo was driven by `cl-repo run` with the published 0.27.39 from `.clients/` in a fresh `HOME`, and the driver's own install and compile lines are left out. All 9 checks held, in 86 s.

```bash
cd harness/cl-repo
./scripts/setup.sh 0.27.38 0.27.39
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-cl-repo")' \
  --eval '(harness-demos-cl-repo:run-stdout-demos)' > stdout-output.txt 2>&1
```

| `V=$(cl-repo --version)` | 0.27.38 | 0.27.39 |
|---|---|---|
| empty fasl root | V is the version line. stderr gets 43,944 lines: 476 `; compiling file`, 3 cl-unicode `;;; Computing Hangul` notes, 2 lines of the #193 warning ("overwrite the type predicate with the slot accessor"). 28.1 s | V is the version line. stderr gets 1 line, trivial-garbage's `.asd` warning. 27.5 s |
| next run, same fasl root | V is the version line. stderr gets 2 lines: trivial-garbage and the Hangul note | V is the version line. stderr gets 1 line, trivial-garbage |
| empty fasl root, `CL_REPO_VERBOSE=1` | (no such variable) | V is the version line. stderr gets the compile, 43,739 lines and 472 `; compiling file`, with no type-predicate warning |

V was already clean in 0.27.38. Its launcher has sent the client's load output to stderr since 0.27.0, and the transcript in #194 came from a tool that shows stdout and stderr together. What 0.27.39 changes is stderr. The client's own build is kept back unless `CL_REPO_VERBOSE=1`, and a failed build shows it before the error. Two kinds of warning still go to stderr: cl-repo's own, and one a file signals while it loads. trivial-garbage's line is the second kind: ASDF warns that `trivial-garbage.asd` also defines `trivial-garbage-tests`.
