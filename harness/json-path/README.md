# JSON: RFC 9535 JSONPath

`harness-demos-json-path` runs [json-path](https://github.com/egao1980/json-path) **0.1.0** from GHCR over documents decoded by json-backend-jzon 0.12.0 (json-protocol 0.14.0). Every result with a known answer is checked (30 checks). [`demo-output.txt`](demo-output.txt) is the last run, on macOS arm64 with SBCL 2.6.11.

## Run

```bash
cd harness/json-path
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-json-path")' \
  --eval '(harness-demos-json-path:run-demos)'
```

## What each section shows

1. **Selectors** on the RFC 9535 bookstore: child, wildcard, negative index, slice with a step, filters with `<`, `&&`, `!`, a name list. `$..price` lists the bicycle first: a hash table's members go by code point.
2. **Normalized paths.** `query-paths` and `query-nodes`; values are the document's own objects (`eq`); `'` and a tab escaped in a member name.
3. **Functions.** `length`, `count`, `match` (anchored) and `search`, `\p{Ll}` through unicode-protocol, `value`. A pattern that is not an I-Regexp (a back-reference) selects nothing and signals nothing.
4. **Mapping.** `:null` is null and `NIL` is false, so `== null` and `== false` pick different rows. One `compile-path` result reused over an alist and a hash table.
5. **Errors.** `json-path-syntax-error` with the query and the 0-based position (a caret under it). An ill-typed function call is rejected at compile time. The library has no restarts; the demo's own `compile-user-path` offers `use-value`, and a `handler-bind` falls back to `$..title`. A path that is neither a string nor a `json-path` is a `type-error`.
