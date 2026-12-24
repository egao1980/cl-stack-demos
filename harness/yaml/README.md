# yaml demo: duplicate keys, UTF-16 input, restarts

`harness-demos-yaml` is a short tour of what **yaml-protocol 0.9.0 and 0.10.0** changed for callers, from GHCR. Everything is in [`src/demo.lisp`](src/demo.lisp). [`demo-output.txt`](demo-output.txt) is the output of the last run, on macOS arm64 with SBCL 2.6.11 (load messages cut, home paths replaced with `~`).

## Run

```bash
cd harness/yaml
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-yaml")' \
  --eval '(uiop:quit (if (harness-demos-yaml:run-demos) 0 1))'
```

It makes 17 checks. `run-demos` returns `NIL` if any check fails or a section stops on an error.

## What each section shows

1. **Duplicate keys** ([yaml-protocol#52](https://github.com/egao1980/yaml-protocol/issues/52)). A config with `host:` twice: last wins by default, `:duplicate-keys :first` keeps the first, `:error` signals `yaml-duplicate-key-error` (also `json-duplicate-name-error`, with line and column). `continue` and `use-value` from a handler. A key that `<<` merged in is no repeat.
2. **UTF-16 and UTF-32 input** ([#57](https://github.com/egao1980/yaml-protocol/issues/57)). UTF-16LE with a BOM, as Windows tools write it, and UTF-32BE without one. A source of another type is a `yaml-parse-error`.
3. **Values with no YAML form** ([#51](https://github.com/egao1980/yaml-protocol/issues/51)). `yaml-unsupported-value-error` with `use-value`; symbol keys get the same text in `:block` and `:json`.
4. **No backend** ([#55](https://github.com/egao1980/yaml-protocol/issues/55)). `yaml-backend-missing` with `store-value`.
5. **Core schema and merge keys** ([#37](https://github.com/egao1980/yaml-protocol/issues/37), [#38](https://github.com/egao1980/yaml-protocol/issues/38), [#39](https://github.com/egao1980/yaml-protocol/issues/39), [#49](https://github.com/egao1980/yaml-protocol/issues/49), [#50](https://github.com/egao1980/yaml-protocol/issues/50)). `007` is 7, `0X1F` and `~/bin` are strings, numbers print in base 10 under `*print-base*` 16, `!!int abc` signals, inline and listed `<<` merges.

## Rough edges found

- [egao1980/yaml-protocol#61](https://github.com/egao1980/yaml-protocol/issues/61): the duplicate-key error points after the value (column 15), not at the key; `(decode 42)` prints an integer range for the type.
