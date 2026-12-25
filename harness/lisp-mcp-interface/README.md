# lisp-mcp: the in-process interface (#153)

`harness-demos-lisp-mcp-interface` is a small host built only on what **lisp-mcp 0.31.0** exports: no `lm::`, no MCP server. It makes its own state (`make-state :root dir`), walks the tool catalog and runs tools through `served-handler` with `*state*` bound. This is the interface `lisp-mcp/agent` now uses ([egao1980/lisp-mcp#153](https://github.com/egao1980/lisp-mcp/issues/153)).

Everything is in [`src/demo.lisp`](src/demo.lisp). [`demo-output.txt`](demo-output.txt) is the last run, from its first scene on (the load log is cut).

## Run

```bash
cd harness/lisp-mcp-interface
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-lisp-mcp-interface")' \
  --eval '(harness-demos-lisp-mcp-interface:run-demos)' > demo-output.txt 2>&1
sed -n '/^======== 1\./,$p' demo-output.txt > demo-output.tmp && mv demo-output.tmp demo-output.txt
```

## Scenes

1. **Catalog.** `tool-catalog` grouped by `tool-def-group`; `find-tool` with its description and `tool-def-annotations` (readOnlyHint); `state-tool-groups`.
2. **Tools in process.** `source-outline` and `source-read` on a temporary project, then `read-project-file`.
3. **Arguments.** `arg-string`, `arg-bool`, `arg-int` on a string-keyed table.
4. **Failure path.** `arg-int` on `"12abc"` signals `bad-argument` (a `lisp-mcp-error`). `handler-case` reports it; `handler-bind` invokes the host's `use-default` restart and gets 10. A tool on a missing file signals `bad-argument` too.
5. **`close-state`.** `repl-spawn` an image, `repl-eval (+ 1 2)`, read its pid from `repl-list`. `close-state` returns NIL, the connection is gone and the image process is dead; a second `close-state` is NIL again; `repl-eval` on the old name is `unknown-connection`.
