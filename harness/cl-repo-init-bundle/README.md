# cl-repo init and cl-repo bundle (client 0.29.0 / 0.30.0)

`harness-demos-cl-repo-init-bundle` drives the installed `cl-repo` client as a subprocess (through process-protocol) and shows the two commands new in 0.29.0 and 0.30.0:

- `cl-repo init` ([cl-repository#322](https://github.com/egao1980/cl-repository/issues/322), PR [#348](https://github.com/egao1980/cl-repository/pull/348)): a new project in the first-party shape, for each template.
- `cl-repo bundle` ([#321](https://github.com/egao1980/cl-repository/issues/321), PR [#349](https://github.com/egao1980/cl-repository/pull/349); follow-up [#350](https://github.com/egao1980/cl-repository/issues/350)): an SBCL executable with its native libraries.

Then the same two steps in Python, `uv init` and PyInstaller, for scale.

Everything happens in a temp directory. Every `cl-repo` call gets `XDG_DATA_HOME=<tmp>/data/`, so the store starts empty and this run fills it from GHCR. The environment that `cl-repo run` set for the demo image (`CL_SOURCE_REGISTRY`, `SBCL_HOME`, `ROS_OPTS`, ...) is removed for the child, as for a user's shell. Bundles are copied to `<tmp>/elsewhere/` and run from an empty directory with only `PATH=/usr/bin:/bin:/usr/sbin:/sbin`, an empty `HOME`, and `<tmp>/data/` renamed away. [`demo-output.txt`](demo-output.txt) is the last run (macOS 27 arm64, Homebrew SBCL 2.6.11, cl-repo 0.30.0, uv 0.13.6, Python 3.15.2, PyInstaller 6.22.3). Home and temp paths are printed as `~` and `<tmp>`. The code is in [`src/`](src/): `init.lisp` (sections 1 to 4), `bundle.lisp` (5 to 7), `compare.lisp` (8 and `run-demos`).

## Run

```bash
cd harness/cl-repo-init-bundle
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-cl-repo-init-bundle")' \
  --eval '(harness-demos-cl-repo-init-bundle:run-demos)' > demo-output.txt 2>&1
```

It needs `cl-repo` 0.30.0 or later on `PATH` (or `HARNESS_CL_REPO=<launcher>`), `uv`, `openssl` (for a throwaway loopback certificate) and network access to GHCR. It takes about a minute once the fasl cache is warm. `HARNESS_KEEP=1` keeps `<tmp>`. The `otool` and `DYLD_PRINT_LIBRARIES` parts run on macOS only. `run-demos` returns NIL when a check fails or a section stops.

## What each section shows

1. **`cl-repo init demo-lib`** (the default library template). The file tree (11 files), the `.asd` (`:version "0.1.0"`, `:author` from `git config user.name`, MIT, `demo-lib/tests` on Rove with the `test-op` link), the function and its test, both workflows (`test.yml` calls `test-system.yml`; `publish-checkout.yml` calls `publish-source.yml`, run by hand), `.gitignore` and `.gitattributes`. Then `cl-repo test` passes as created.
2. **`--template protocol`** (`kv-protocol`). Generic functions, a `use-value` restart in an `:around` method, conditions named after the protocol (`kv-error`, `kv-not-found`), an in-memory backend, and a test that invokes the restart through `handler-bind`. `cl-repo test` passes. The workflows are the library's, byte for byte.
3. **`--template app`** (`hello`, with `--author` and `--description`). `cli-protocol` + `cli-backend-clingon`, `:entry-point "hello:main"`, `:build-pathname "bin/hello"`. `cl-repo test` passes.
4. **An existing directory.**
   - A clone with its own `README.md`, `LICENSE` and `.gitignore`: `cl-repo init` with no name takes the directory's name (`my-clone`). README and LICENSE are untouched. `.gitignore` keeps its lines first and gets only the missing ones (`*.fasl` is not added twice).
   - A clone that has `src/package.lisp`: refused with `already has src/package.lisp; nothing written`, exit 1. The directory is byte for byte as it was.
   - `init` again in `my-clone/`: refused, with the seven clashing files listed.
   - `My_App` (not an ASDF system name) and `--template web` are refused. Neither writes a file.
5. **`cl-repo bundle` on the app template.**
   - `dist/hello/hello`, 40.5 MB, no `lib/`. `--output dist-z/ --compression` gives 11.1 MB.
   - From elsewhere, with the store hidden: `--name Ada` prints `Hello, Ada!` and exits 0, the default name works, `--help` prints the usage, an unknown option exits 2 (cli-protocol's usage error). Startup median is 0.06 s (0.11 s compressed).
   - `otool -L` shows the executable links `/opt/homebrew/opt/zstd/lib/libzstd.1.dylib`: Homebrew SBCL's runtime. That library is not in the bundle ([#353](https://github.com/egao1980/cl-repository/issues/353)).
   - **5b.** `cl-repo bundle` on the library of section 1: `demo-lib has no entry point; add :entry-point "demo-lib:main"`, exit 1, no `dist/`.
6. **An app with a native library** (`snappy-tool` on cl-stack-snappy, as in the PR's CI step).
   - The bundle pulls cl-stack-snappy and its closure into the fresh store and copies `lib/libsnappy.1.dylib` (61 KB) next to the 45.7 MB executable.
   - From elsewhere, store hidden, `DYLD_PRINT_LIBRARIES=1`: the round trip works. Outside `/usr/lib` and `/System`, dyld loads the executable, Homebrew's libzstd and `<tmp>/elsewhere/snappy-tool/lib/libsnappy.1.dylib`, and nothing from a store.
   - Exit codes: `main` returning NIL exits 1. An unhandled error prints `Fatal condition:` and a backtrace and exits **99**, where the reference says 1 ([#352](https://github.com/egao1980/cl-repository/issues/352)).
7. **A TLS app** (`tls-tool`: cl-stack-ssl, usocket and bordeaux-threads; a TLS echo on 127.0.0.1 with a thread as the server). This is the known limit of #350, shown as it happens:
   - The bundle builds (exit 0) and copies `libssl.3.dylib` and `libcrypto.3.dylib` into `lib/`.
   - **7a/7b.** It does not start, with the store hidden or not. `CL-STACK-SSL:RESTORE-SSL-STATE` hits a memory fault in the init hooks, which run `(CL-REPO-BUNDLE::REOPEN-LIBRARIES CL-STACK-SSL:RESTORE-SSL-STATE)` in that order. So the bundle's hook already runs first.
   - **7c.** With cl-stack-ssl's start-up work switched off (`CL_STACK_SSL_NO_SYSTEM_CERTS`, `CL_STACK_SSL_NO_TLS_DEFAULTS`), `main` runs and `OpenSSL_version` answers **`LibreSSL 3.3.6`**, then the handshake faults.
   - **7d.** `DYLD_PRINT_LIBRARIES` shows why: Security.framework (opened for the OS trust store) brings `/usr/lib/libcrypto.46.dylib` and `/usr/lib/libssl.48.dylib` (macOS's LibreSSL) in before the bundle's `libssl.3.dylib`, and the OpenSSL symbols resolve to them.
   - **7e.** Control: the same system saved with a plain `sb-ext:save-lisp-and-die`, where SBCL reopens the libraries itself, prints `OpenSSL 3.5.9` and completes the round trip.
   - Filed as [#351](https://github.com/egao1980/cl-repository/issues/351).
   - Also visible here: cl-stack-ssl, cl+ssl and cffi resolve from the client's own tree (`~/.cl-repository-client…`, see [#172](https://github.com/egao1980/cl-repository/issues/172)), so hiding `<tmp>/data/` does not hide them. The bundle copied its libssl from there.
8. **Python.**
   - `uv init` (default, `--package`, `--lib`) writes 4 or 5 files: `pyproject.toml`, `.python-version`, a README and the package. There are no tests, no CI workflow and no LICENSE. `uv run py-app` runs the stub.
   - PyInstaller on [`python/hello.py`](python/hello.py) (argparse, the app template's program): `--onedir` is 22.0 MB in 3 files, `--onefile` is 10.1 MB. Both print the same `Hello, Ada!` from elsewhere.

The summary table, from the last run (bundle build times with a warm fasl cache and a current lock; the first snappy bundle, pulls included, took about 10 s):

| build | build s | files | size MB | first s | median s |
|---|---|---|---|---|---|
| `cl-repo bundle` | 1.6 | 1 | 40.5 | 0.063 | 0.063 |
| `cl-repo bundle --compression` | 2.0 | 1 | 11.1 | 0.110 | 0.105 |
| PyInstaller `--onedir` | 2.5 | 3 | 22.0 | 0.069 | 0.067 |
| PyInstaller `--onefile` | 1.7 | 1 | 10.1 | 0.287 | 0.287 |

| command | files | tests | CI workflows | LICENSE |
|---|---|---|---|---|
| `cl-repo init` (library / protocol / app) | 11 / 13 / 11 | Rove, passing | test, publish | MIT |
| `uv init` (default / `--package` / `--lib`) | 4 / 4 / 5 | none | none | none |

## Issues found

- [cl-repository#351](https://github.com/egao1980/cl-repository/issues/351): a bundled cl-stack-ssl app faults at start on macOS. Its OpenSSL calls reach the system LibreSSL that Security.framework loaded, not the bundled OpenSSL 3. A plain saved image works (section 7).
- [cl-repository#352](https://github.com/egao1980/cl-repository/issues/352): an unhandled error in a bundle exits 99 (UIOP's fatal-condition handler), not 1 as documented (section 6).
- [cl-repository#353](https://github.com/egao1980/cl-repository/issues/353): with Homebrew SBCL, the executable links Homebrew's `libzstd`, which is not bundled. A Mac without it can't start the program (section 5).
- Known, not new: every cl-repo command prints the trivial-garbage `.asd` warning ([#297](https://github.com/egao1980/cl-repository/issues/297)); the demo hides that line.
