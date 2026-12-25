# lisp-mcp code index demo (#91, #93)

`harness-demos-code-index` runs **lisp-mcp 0.29.0** in process (`make-lisp-mcp-server :tools "code"`, tools through `mcp-protocol:call-tool`) on a root it generates under the temporary directory: 40 repositories (each with a `.git` file, a package, a macro file with a `&body` macro and 50 source files of 21 defuns), 2080 Lisp files. It deletes the root at the end.

Everything is in [`src/demo.lisp`](src/demo.lisp). [`demo-output.txt`](demo-output.txt) is the last run, from its first line on (the load log is cut; the temporary directory shows as `<tmp>`).

## Run

```bash
cd harness/code-index
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-code-index")' \
  --eval '(harness-demos-code-index:run-demos)' > demo-output.txt 2>&1
sed -n '/^40 repositories/,$p' demo-output.txt > demo-output.tmp && mv demo-output.tmp demo-output.txt
```

## Scenes

1. **`source-find-definitions` over the root.** The first call builds the index (every file read once); the next ones read only the files whose summary names the symbol, so they answer in milliseconds. An unexported helper is found the same way.
2. **`source-find-references` and `source-packages`, warm.** References parse the files that mention the symbol (52 here: the macro is used everywhere); `source-packages` answers from the package forms the index keeps, reading no file.
3. **`edit`.** Code using the repository's `with-step` macro is re-indented by its `&body`. Another file changing on disk costs one read; a new macro (`with-two`) in `macros.lisp` makes the edit learn indentation again from the macro file only, and the new code indents by it. An edit in another repository and back.
4. **Failure paths.** A file that is not UTF-8 is listed in the skipped note while the call answers. A path outside the root is a tool error; in process `resolve-project-path` signals `lisp-mcp:path-outside-root`, and the demo's `use-inside` restart resolves another path instead.

5. **The index on disk (0.29.0, [#93](https://github.com/egao1980/lisp-mcp/issues/93)).** Each step makes a new server, as a restart would. Without `:index-cache` (`--index-cache DIR`) a restarted server reads every file again; with it the first run writes one file per root and the next one loads it and answers in a fraction of the cold time. A file changed while no server ran is read again and its new defun found. Failure path: an index file from another version (with a `#.` form in it) is ignored with no error and no code run; the project is read and the file written again.

Before 0.18.0 each of the calls in scenes 1 and 2 listed and parsed every file under the root again; on a 7600-file workspace that was 17 to 20 s per call (numbers in [lisp-mcp#92](https://github.com/egao1980/lisp-mcp/pull/92)).
