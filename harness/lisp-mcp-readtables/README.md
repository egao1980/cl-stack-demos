# lisp-mcp: files in another readtable's syntax (#135)

`harness-demos-lisp-mcp-readtables` runs **lisp-mcp 0.24.0** on **lisp-source-protocol 0.5.0** in process (`make-lisp-mcp-server :tools "code"`, tools through `mcp-protocol:call-tool`) on one file it writes under the temporary directory. The file uses `named-readtables:in-readtable`, an `eval-when` that sets `*readtable*` to wasm-protocol's `#w`, cl-interpol style `#?"…"` and `[1, 2]` / `{:a 1, :b 2}`. Nothing is loaded or evaluated: the server knows none of these syntaxes.

Everything is in [`src/demo.lisp`](src/demo.lisp). [`demo-output.txt`](demo-output.txt) is the last run, from its first scene on (the load log is cut).

## Run

```bash
cd harness/lisp-mcp-readtables
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-lisp-mcp-readtables")' \
  --eval '(harness-demos-lisp-mcp-readtables:run-demos)' > demo-output.txt 2>&1
sed -n '/^======== 1\./,$p' demo-output.txt > demo-output.tmp && mv demo-output.tmp demo-output.txt
```

## Scenes

1. **The file** and its opaque regions, as lisp-source-protocol reads them.
2. **Index.** `source-outline`, `source-check` (one `note opaque-syntax … read opaquely` per region, no error), `source-read` with a pattern whose hole is a region, `source-find-definitions`.
3. **One batched edit** around and on the regions: insert a new `#w` form, wrap the form holding one, move a function with `[1, 2]`, insert code in `[3, 4]` syntax, rename a function. The dry-run diff, then the write; every original region is found byte for byte in the new file.
4. **Failure path.** Replacing a region with `#w(module (; ) ;)`: WAT's `(; ;)` comment is not Lisp's, the rule finds no end, the edit is refused and the file is unchanged. In process: `edit-input-unreadable` with the `opaque-region-unterminated` diagnostic, and a stale hash (`stale-source`) answered with its `continue` restart.
