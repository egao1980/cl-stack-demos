# CLI demo: shell completion from the command tree

`harness-demos-cli-completion` is a tour of **cli-protocol 0.5.0** (with cli-backend-clingon 0.5.0) from GHCR: `emit-completion` ([cli-protocol#14](https://github.com/egao1980/cli-protocol/issues/14)) and its typed conditions ([cli-protocol#25](https://github.com/egao1980/cli-protocol/issues/25)), the Click shell-completion job behind the [Python to Common Lisp](https://egao1980.github.io/python-to-cl/) CLI page.

The app is `notes`: a `--config FILE` option, a `-q` flag, and three subcommands. `export` has a choice option `--format html|pdf|epub`, a directory option `--out-dir` and file arguments; `sync` takes `origin` or `backup`.

Every result with a known answer is checked (42 checks). [`demo-output.txt`](demo-output.txt) is the last run, on macOS arm64 with SBCL 2.6.11, home and temp paths replaced by `~` and `<tmp>`.

## Run

```bash
cd harness/cli-completion
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-cli-completion")' \
  --eval '(harness-demos-cli-completion:run-demos)' > demo-output.txt 2>&1
```

Needs `bash` on `PATH`; `/bin/bash` and `zsh` are used when present, skipped otherwise. Runs in a couple of seconds.

## What each section shows

1. **`emit-completion`.** The bash and zsh scripts for the same tree: the bash `compgen -W` lines for options, choices, subcommands and fixed arguments, and the head of the zsh `_arguments` script.
2. **bash.** The script written to a temp file and sourced in a real `bash --norc` (Homebrew bash 5.3), `complete -p notes`, then `COMPREPLY` for 13 command lines in a directory holding `cat.png ideas.md todo.md out/`: subcommands and a prefix, root and subcommand options, choice values (`--format `, `-f p`, `--format=e`), file arguments, a directory option, the `--config` file, fixed arguments, and a subcommand with no free arguments.
3. **macOS `/bin/bash` 3.2.** The same 13 cases; bash 3.2 has no `compopt`, the script still works.
4. **zsh.** `zsh -n` on the script and `compinit` + `source` registering `_notes`.
5. **The choice at parse time.** `--format pdf` parses; `--format docx` is a `cli-invalid-choice` (a `cli-parse-error`) carrying the value, the choices and the option. A handler invoking `use-value "html"` lets the parse go on with `html`.
6. **Unknown shell.** `:tcsh` is a `cli-usage-error`; the `use-value` restart picks `:bash`.
7. **Clean exit and bad definitions.** `notes --help` signals `cli-help-requested`, a `cli-exit` that an `(error ...)` clause lets through. `:kind :integr` is a `type-error` at `make-option`; no backend is a `cli-no-backend`.

Parity (cli-protocol's own tests, `tests/completion/click_reference.py`, Click 8.5, same tree, 23 cases): bash 23 of 23 agree. pwsh 19 of 23 (PowerShell falls back to path completion).
