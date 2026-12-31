# CLI demo: shell completion, static and dynamic

`harness-demos-cli-completion` is a tour of **cli-protocol 0.9.0** (with cli-backend-clingon 0.6.0) from GHCR: `emit-completion` ([cli-protocol#14](https://github.com/egao1980/cli-protocol/issues/14)), its typed conditions ([cli-protocol#25](https://github.com/egao1980/cli-protocol/issues/25)) and dynamic completion, values computed at TAB time ([cli-protocol#17](https://github.com/egao1980/cli-protocol/issues/17)), and a shell added from outside on the exported completion model ([cli-protocol#27](https://github.com/egao1980/cli-protocol/issues/27)), the Click shell-completion job behind the [Python to Common Lisp](https://egao1980.github.io/python-to-cl/) CLI page.

The static app is `notes`: a `--config FILE` option, a `-q` flag, and three subcommands. `export` has a choice option `--format html|pdf|epub`, a directory option `--out-dir` and file arguments; `sync` takes `origin` or `backup`.

The dynamic app ([`src/notes.lisp`](src/notes.lisp), system `harness-demos-cli-completion/notes`) is also `notes`, with callbacks that read the current directory at TAB time: `sync` offers the remotes in `./remotes` (URL as help), `open` the `./*.md` note names, and `open --tag` the lines of `./tags`.

Every result with a known answer is checked (92 checks). [`demo-output.txt`](demo-output.txt) is the last run, on macOS arm64 with SBCL 2.6.11, home and temp paths replaced by `~` and `<tmp>`.

## Run

```bash
cd harness/cli-completion
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-cli-completion")' \
  --eval '(harness-demos-cli-completion:run-demos)' > demo-output.txt 2>&1
```

Needs `bash` on `PATH`; `/bin/bash` and `zsh` are used when present, skipped otherwise. Section 10 starts a fresh Lisp once per TAB with `process-protocol:fresh-image-command` (SBCL only: the wrapper passes `--end-toplevel-options`). Runs in under ten seconds.

## What each section shows

1. **`emit-completion`.** The bash and zsh scripts for the same tree: the bash `compgen -W` lines for options, choices, subcommands and fixed arguments, and the head of the zsh `_arguments` script.
2. **bash.** The script written to a temp file and sourced in a real `bash --norc` (Homebrew bash 5.3), `complete -p notes`, then `COMPREPLY` for 13 command lines in a directory holding `cat.png ideas.md todo.md out/`: subcommands and a prefix, root and subcommand options, choice values (`--format `, `-f p`, `--format=e`), file arguments, a directory option, the `--config` file, fixed arguments, and a subcommand with no free arguments.
3. **macOS `/bin/bash` 3.2.** The same 13 cases; bash 3.2 has no `compopt`, the script still works.
4. **zsh.** `zsh -n` on the script and `compinit` + `source` registering `_notes`.
5. **The choice at parse time.** `--format pdf` parses; `--format docx` is a `cli-invalid-choice` (a `cli-parse-error`) carrying the value, the choices and the option. A handler invoking `use-value "html"` lets the parse go on with `html`.
6. **Unknown shell.** `:tcsh` is a `cli-usage-error`; the `use-value` restart picks `:bash`.
7. **Clean exit and bad definitions.** `notes --help` signals `cli-help-requested`, a `cli-exit` that an `(error ...)` clause lets through. `:kind :integr` is a `type-error` at `make-option`; no backend is a `cli-no-backend`.
8. **`complete-words`.** Items `(kind value help)` for subcommands (with their help), remotes from `./remotes` in file order, note names, a prefix, choices and a `:file` option. Then a new note and a new remote appear on the next call, same app object.
9. **A failing callback.** No `./tags`: `open` fails inside the `--tag` callback and `complete-words` signals `cli-completion-error` with the `file-does-not-exist` as cause. The first `continue` restart is "Drop this completion source." (before 0.6.1 it was OPEN's own "Retry opening", which looped: [cli-protocol#39](https://github.com/egao1980/cli-protocol/issues/39), found by this demo). With `continue` the source is dropped; after writing `./tags` its lines come back.
10. **bash calls the program back.** `emit-completion :bash :dynamic t`, a `bin/notes` sh wrapper that starts SBCL and calls `cli:main`, the raw answer (`_NOTES_COMPLETE=bash COMP_WORDS=… COMP_CWORD=… notes` → `KIND<TAB>VALUE<TAB>HELP` lines, exit 0), then 8 TABs in a real `bash --norc`, about 0.2 s each. The `--tag` TAB with no `./tags` gives nothing and returns. After writing `./tags` and adding a remote, the same script offers them.
11. **Four shells.** Dynamic scripts for bash, zsh, fish and PowerShell; `zsh -n` on the zsh one.
12. **Another shell.** A `write-completion` method for `:lines` written in the demo with exports only (`completion-nodes`, node and entry readers). Before registration `emit-completion :lines` is a `cli-usage-error`; after `(register-completion-shell :lines :aliases '(:ln))` it shows in `completion-shells` and `"LN"` (alias, any case) writes one line per node. The `notes export` entries show the model (choice, directory, flag). Unknown `:tcsh` now lists `lines`, and `use-value "ln"` picks it; `:dynamic t` on it is a `cli-usage-error` (no dynamic writer).
13. **Which subcommand matched.** The third value of `parse` (0.9.0, [cli-protocol#42](https://github.com/egao1980/cli-protocol/issues/42)) is the subcommand path: `("remote" "add")`, `("open")`, `NIL`. A `dispatch` function uses one command tree and the path, no handlers and no look at `argv`. A mistyped command has path `NIL` and stays in the free arguments.

Parity (cli-protocol's own tests, `tests/completion/click_reference.py`, Click 8.5, same tree, 23 cases): bash 23 of 23 agree. pwsh 19 of 23 (PowerShell falls back to path completion). `complete-words`: 23 of 23.
