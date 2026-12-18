# Signals on five Lisps: process-protocol 0.7.0 and 0.11.0

`harness-demos-signals-lisps` runs one short tour of **process-protocol 0.7.0** signals (from GHCR) on **SBCL, ECL, CCL and ABCL** on macOS ([process-protocol#18](https://github.com/egao1980/process-protocol/issues/18), PR [#20](https://github.com/egao1980/process-protocol/pull/20)). Before 0.7.0 only SBCL had signal numbers and handlers. The **Miser** row (process-protocol 0.11.0, [#34](https://github.com/egao1980/process-protocol/issues/34)) has numbers and `raise-signal` but no handlers: Miser has no signal handler API, so `signals-supported-p` is `NIL` and `set-signal` signals `process-signal-error`.

Each run shows:

- `signals-supported-p`, `valid-signals` and the numbers of `:hup :int :term :usr1 :usr2 :chld` (ECL: `ext:+sigX+`; CCL: its interface database; ABCL: the JVM).
- The signals each Lisp keeps for itself: `set-signal` refuses them with `process-signal-error` and `get-signal` stays `:default`. ECL keeps `:usr1`, CCL keeps `:usr1` and `:usr2`.
- `raise-signal` on the first catchable signal: the handler gets the signal's number (CCL runs it in a watcher thread).
- `:ignore`, then `raise-signal`: the process keeps running.
- An unknown name: `signal-number :sigbogus` signals `process-signal-error`, and the `use-value` restart with `:term` returns 15.

[`demo-output.txt`](demo-output.txt) is the last run (compile output cut). Each `[ok]` line is a check; each Lisp ends with its count.

## Run

```bash
cd harness/signals-lisps
L='(asdf:load-system "harness-demos-signals-lisps")'
R='(uiop:quit (if (harness-demos-signals-lisps:run-demos) 0 1))'
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' --eval "$L" --eval "$R"
cl-repo run -- ros -L ecl/26.5.5 +Q run -- --eval "$L" --eval "$R" < /dev/null
cl-repo run -- ros -L ccl-bin/1.14 +Q run -- --eval "$L" --eval "$R" < /dev/null
cl-repo run -- ros -L abcl-bin/1.9.3 +Q run -- --eval "$L" --eval "$R" < /dev/null
```

Miser: `cl-repo run -- ros -L miser/0.1.0 +Q run -- --eval "$L" --eval "$R" < /dev/null` (the captured row ran on a Miser build of upstream main).

Needs `ros` with `ecl/26.5.5`, `ccl-bin/1.14` and `abcl-bin/1.9.3`. A few seconds per Lisp once compiled.
