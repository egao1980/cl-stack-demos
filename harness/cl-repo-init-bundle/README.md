# cl-repo init and cl-repo bundle

`harness-demos-cl-repo-init-bundle` drives the installed `cl-repo` client as a subprocess (through process-protocol) and shows the two commands new in 0.29.0 and 0.30.0:

- `cl-repo init` ([cl-repository#322](https://github.com/egao1980/cl-repository/issues/322), PR [#348](https://github.com/egao1980/cl-repository/pull/348)): a new project in the first-party shape, for each template.
- `cl-repo bundle` ([#321](https://github.com/egao1980/cl-repository/issues/321), PR [#349](https://github.com/egao1980/cl-repository/pull/349); fixes in 0.30.1, PR [#354](https://github.com/egao1980/cl-repository/pull/354); follow-up [#350](https://github.com/egao1980/cl-repository/issues/350)): an SBCL executable with its native libraries. Since 0.47.0 also their licence and notice files ([#580](https://github.com/egao1980/cl-repository/issues/580)).

Then the same two steps in Python, `uv init` and PyInstaller, for scale.

Everything happens in a temp directory. Every `cl-repo` call gets `XDG_DATA_HOME=<tmp>/data/`, so the store starts empty and this run fills it from GHCR. The environment that `cl-repo run` set for the demo image (`CL_SOURCE_REGISTRY`, `SBCL_HOME`, `ROS_OPTS`, ...) is removed for the child, as for a user's shell. Bundles are copied to `<tmp>/elsewhere/` and run from an empty directory with only `PATH=/usr/bin:/bin:/usr/sbin:/sbin`, an empty `HOME`, and `<tmp>/data/` renamed away. [`demo-output.txt`](demo-output.txt) is the last run (macOS 27 arm64, Homebrew SBCL 2.6.11, cl-repo 0.47.0, uv 0.13.6, Python 3.15.2, PyInstaller 6.22.3). Home and temp paths are printed as `~` and `<tmp>`; `<scratch>` is where this run's client was installed. The code is in [`src/`](src/): `init.lisp` (sections 1 to 4), `bundle.lisp` (5 to 7), `compare.lisp` (8 and `run-demos`).

## Run

```bash
cd harness/cl-repo-init-bundle
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-cl-repo-init-bundle")' \
  --eval '(harness-demos-cl-repo-init-bundle:run-demos)' > demo-output.txt 2>&1
```

It needs `cl-repo` 0.47.0 or later on `PATH` (or `HARNESS_CL_REPO=<launcher>`), `uv`, `openssl` (for a throwaway loopback certificate) and network access to GHCR. It takes about a minute once the fasl cache is warm. `HARNESS_KEEP=1` keeps `<tmp>`. The `otool` and `DYLD_PRINT_LIBRARIES` parts run on macOS only. `run-demos` returns NIL when a check fails or a section stops.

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
   - `dist/hello/hello`, 42.1 MB, and `lib/libzstd.1.dylib`: Homebrew SBCL's runtime links Homebrew's zstd, so the bundle carries it. `--output dist-z/ --compression` gives 11.4 MB. `licenses/zstd/` holds zstd's `LICENSE` and `COPYING`, taken from its Homebrew keg.
   - From elsewhere, with the store hidden: `--name Ada` prints `Hello, Ada!` and exits 0, the default name works, `--help` prints the usage, an unknown option exits 2 (cli-protocol's usage error). Startup median is 0.07 s (0.11 s compressed).
   - `otool -L` shows the executable links `@executable_path/lib/libzstd.1.dylib`, and nothing from `/opt/homebrew` ([#353](https://github.com/egao1980/cl-repository/issues/353), fixed in 0.30.1).
   - **5b.** `cl-repo bundle` on the library of section 1: `demo-lib has no entry point; add :entry-point "demo-lib:main"`, exit 1, no `dist/`.
6. **An app with a native library** (`snappy-tool` on cl-stack-snappy, as in the PR's CI step).
   - The bundle pulls cl-stack-snappy and its closure into the fresh store and copies `lib/libsnappy.1.dylib` (61 KB, linked as `@loader_path`) next to the executable, and cl-stack-snappy's `LICENSE` and `NOTICE` to `licenses/cl-stack-snappy/`.
   - From elsewhere, store hidden, `DYLD_PRINT_LIBRARIES=1`: the round trip works. Outside `/usr/lib` and `/System`, dyld loads the executable and `<tmp>/elsewhere/snappy-tool/lib/` (libzstd, libsnappy), nothing from a store or Homebrew.
   - Exit codes: `main` returning NIL exits 1. An unhandled error prints `Fatal condition:` and a backtrace and exits 1, as the reference says ([#352](https://github.com/egao1980/cl-repository/issues/352), 0.30.0 exited 99).
7. **A TLS app** (`tls-tool`: cl-stack-ssl, usocket and bordeaux-threads; a TLS echo on 127.0.0.1 with a thread as the server).
   - The bundle builds (exit 0) and copies `libssl.3.dylib` and `libcrypto.3.dylib` into `lib/` (linked to each other as `@loader_path`). cl-stack-ssl's `LICENSE` and `NOTICE` (which names OpenSSL's licence) are in `licenses/cl-stack-ssl/`.
   - **7a.** From elsewhere, store hidden: `OpenSSL 3.5.9`, the round trip (`echo: ping`), exit 0. CFFI's libssl record names `<tmp>/elsewhere/tls-tool/lib/libssl.3.dylib`, so a library that reloads itself finds the bundled copy (#350).
   - **7b.** `DYLD_PRINT_LIBRARIES`: the bundle's `libcrypto.3` and `libssl.3` load before the `/usr/lib/libcrypto.46` / `libssl.48` (macOS's LibreSSL) that Security.framework brings. In 0.30.0 the bundle reopened the libraries in reverse, LibreSSL came first, its symbols won, and the app hit a memory fault in `CL-STACK-SSL:RESTORE-SSL-STATE` ([#351](https://github.com/egao1980/cl-repository/issues/351), fixed in 0.30.1).
   - **7c.** Control: the same system saved with a plain `sb-ext:save-lisp-and-die` prints the same `OpenSSL 3.5.9` and round trip, from the paths the build used (the client's own tree, `~/.cl-repository-client…`: cl-stack-ssl resolves there, [#172](https://github.com/egao1980/cl-repository/issues/172)).
   - Not fixed here: `cl+ssl:reload` after cl-stack-ssl loaded faults on macOS in any image, bundled or not ([cl-stack-ssl#38](https://github.com/egao1980/cl-stack-ssl/issues/38)).
8. **Python.**
   - `uv init` (default, `--package`, `--lib`) writes 4 or 5 files: `pyproject.toml`, `.python-version`, a README and the package. There are no tests, no CI workflow and no LICENSE. `uv run py-app` runs the stub.
   - PyInstaller on [`python/hello.py`](python/hello.py) (argparse, the app template's program): `--onedir` is 22.0 MB in 3 files, `--onefile` is 10.1 MB. Both print the same `Hello, Ada!` from elsewhere.

The summary table, from the last run (bundle build times with a warm fasl cache and a current lock; the first snappy bundle, pulls included, took about 10 s):

| build | build s | files | size MB | first s | median s |
|---|---|---|---|---|---|
| `cl-repo bundle` | 1.8 | 4 | 42.9 | 0.065 | 0.065 |
| `cl-repo bundle --compression` | 2.2 | 4 | 12.2 | 0.110 | 0.110 |
| PyInstaller `--onedir` | 2.5 | 3 | 22.0 | 0.072 | 0.065 |
| PyInstaller `--onefile` | 1.7 | 1 | 10.1 | 0.283 | 0.349 |

| command | files | tests | CI workflows | LICENSE |
|---|---|---|---|---|
| `cl-repo init` (library / protocol / app) | 11 / 13 / 11 | Rove, passing | test, publish | MIT |
| `uv init` (default / `--package` / `--lib`) | 4 / 4 / 5 | none | none | none |

## Issues found

- [cl-repository#351](https://github.com/egao1980/cl-repository/issues/351): a bundled cl-stack-ssl app faulted at start on macOS, its OpenSSL calls reaching the system LibreSSL. Fixed in 0.30.1 (section 7).
- [cl-repository#352](https://github.com/egao1980/cl-repository/issues/352): an unhandled error exited 99. Fixed in 0.30.1: exit 1 (section 6).
- [cl-repository#353](https://github.com/egao1980/cl-repository/issues/353): with Homebrew SBCL the executable linked Homebrew's `libzstd`. Fixed in 0.30.1: copied into `lib/` (section 5).
- [cl-stack-ssl#38](https://github.com/egao1980/cl-stack-ssl/issues/38): `cl+ssl:reload` faults on macOS after cl-stack-ssl loaded (found while fixing #351).
- Left for later ([#350](https://github.com/egao1980/cl-repository/issues/350)): `.app` / Windows GUI / AppImage packaging, CCL and ECL.
- Known, not new: every cl-repo command prints the trivial-garbage `.asd` warning ([#297](https://github.com/egao1980/cl-repository/issues/297)); the demo hides that line.
