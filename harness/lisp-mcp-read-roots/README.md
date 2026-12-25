# lisp-mcp: read-only roots (#172)

`harness-demos-lisp-mcp-read-roots` runs **lisp-mcp 0.30.0** in process (`make-lisp-mcp-server :tools "code" :read-roots (list dir)`, tools through `mcp-protocol:call-tool`). The project root is a fresh temporary directory with one file. The read root is the installed source of a published system, `lisp-source-protocol`, where cl-repo put it (`~/.local/share/cl-repository/systems/lisp-source-protocol/<v>/`).

Everything is in [`src/demo.lisp`](src/demo.lisp). [`demo-output.txt`](demo-output.txt) is the last run, from its first scene on (the load log is cut).

## Run

```bash
cd harness/lisp-mcp-read-roots
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-lisp-mcp-read-roots")' \
  --eval '(harness-demos-lisp-mcp-read-roots:run-demos)' > demo-output.txt 2>&1
sed -n '/^======== 1\./,$p' demo-output.txt > demo-output.tmp && mv demo-output.tmp demo-output.txt
```

## Scenes

1. **Roots.** The project root, the read root and the published file.
2. **`source-outline`** on that file by absolute path.
3. **`source-read`** of one form by pattern.
4. **`source-check`**: clean.
5. **Failure path.** `edit` on the file is a tool error that names the read-only root ("Nothing was written."); the file is byte for byte the same. Inside the server this is the condition `path-in-read-only-root`, a `path-outside-root`; it has no restart, the tool turns it into the error result.
6. **`source-find-definitions`** finds the project's function and does not scan the read root.
7. **Without `--read-root`** the same `source-outline` is refused: outside the project root.
8. **CLI.** The `--read-root` line of `lisp-mcp --help`.
