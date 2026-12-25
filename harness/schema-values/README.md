# Schema values demo: one value, no schema class

`harness-demos-schema-values` shows **schema-protocol 0.6.0** `validate-value` and `value-valid-p` from GHCR ([schema-protocol#31](https://github.com/egao1980/schema-protocol/issues/31), brief: [schema.md](https://github.com/egao1980/cl-stack/blob/main/docs/capabilities/schema.md)).

The scene: option values from a command line, all strings. Each one is checked against the type and slot options its option declares, with no schema class per option. command-protocol 0.1.1 checks command arguments the same way.

Every result is checked (13 checks); the last line counts the mismatches. Code: [`src/demo.lisp`](src/demo.lisp). Output of one run: [`demo-output.txt`](demo-output.txt).

## Run

```bash
cd harness/schema-values
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-schema-values")' \
  --eval '(uiop:quit (if (harness-demos-schema-values:run-demos) 0 1))' > demo-output.txt 2>&1
```

No network after the packages are installed. A run takes a few seconds.

## What each section shows

1. **Values that fit.** `"8"` with `:coerce t` comes back as `8` for `(integer 1 64)`, `"warn"` as `:warn` for a `member` type, an e-mail passes `:format :email`. Without `:coerce` the string `"8"` does not fit.
2. **Values that do not fit.** `schema-validation-error` lists every issue. Paths are relative to the value: `nil` for the value itself, `(1)` for a list element. `:min-length` on a list bounds the list.
3. **A schema type.** `(validate-value 'endpoint table)` returns an `endpoint` instance; its issues carry the field path, `("host")`, `("port")`.
4. **Failure paths.** A type that names no type signals `schema-unknown-type` (a `schema-error`, not a validation error), from `value-valid-p` too. A `handler-bind` invokes `use-value` with a fallback, which comes back unchecked.

## Issues found

None.
