# A command-line program on one dependency: cl-stack-cli

`harness-demos-cli-facade` is `counter`, a small command-line program whose only dependency is **[cl-stack-cli](https://github.com/egao1980/cl-stack-cli) 0.1.0**. The facade brings the protocols a terminal program needs, each with its backend, so the program names none and starts with nothing unset and no warning.

[`src/counter.lisp`](src/counter.lisp) is the program; [`src/demo.lisp`](src/demo.lisp) runs it the way a person would and prints the command line, standard output, standard error and the exit code.

1. What one `(asdf:load-system "cl-stack-cli")` loaded, with versions, and the backend in use for each concern. HTTP and third-party loggers are not loaded.
2. Arguments and a subcommand (`cli-protocol` on clingon): `--help`, `count --unit words`, the PowerShell spelling `-Unit`.
3. A config value from a TOML file, then overridden from the environment with `COUNTER_UNIT` (`cl-stack-config`; the variable is set through `process-protocol`).
4. Log lines on standard error at `--log-level info`, and from `COUNTER_LOG_LEVEL`. A level that does not exist is the condition `unknown-log-level`; a handler takes its `use-value` restart.
5. A child process (`process-protocol` on `process-backend-uiop`).
6. Exit codes and messages: an application condition with its own code (`no-such-file`, 66, through `condition-exit-code`), the same run with the handler taking the `skip-file` restart, a wrong command line (2), `--version` (0).
7. The same program as a real process: a fresh image that calls `cl-stack-cli:main`, and the exit codes the operating system saw.

## Run

```bash
cd harness/cli-facade
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-cli-facade")' \
  --eval '(uiop:quit (if (harness-demos-cli-facade:run-demos) 0 1))' > demo-output.txt 2>&1
```

Needs nothing but SBCL and `cl-repo` (with Roswell: `ros +Q run --` in place of `sbcl`). A run exits 1 when a result is not the expected one. Log timestamps are printed as `<time>`. [`demo-output.txt`](demo-output.txt) is a run on Windows with the published 0.1.0, without the compiler's lines.

## Found on the way

Filed on the owners and left visible in `counter.lisp`:

- [cl-stack-config#19](https://github.com/egao1980/cl-stack-config/issues/19): on Windows a config path given as a string with a drive letter is not found; the program passes a pathname.
- [cl-stack-config#20](https://github.com/egao1980/cl-stack-config/issues/20): the environment layer reads the environment by itself on SBCL only; the program passes `:environ` from `process-protocol:environment`.
- [cl-stack-config#21](https://github.com/egao1980/cl-stack-config/issues/21): no configuration without a file, so `COUNTER_UNIT` alone, with no `--config`, is not read.
