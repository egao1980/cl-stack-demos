# JSON: duplicate names, errors, HTTP bodies, key order, values outside the mapping, several texts

The [demo](src/demo.lisp) runs on Jzon and Yason (and the built-in backend for `decode-all`).

- **Duplicate names** (json-protocol 0.6.0): the input `{"color":"blue","color":"gold"}` has two values for one name. The demo binds `stack-json:*json-duplicate-keys*` to `:error` and overrides it on individual calls. Both backends return `"blue"` for `:first` and `"gold"` for `:last`. The call without an override signals `json-parse-error` and identifies `color`.
- **Errors in place** (0.7.0, [errors.lisp](src/errors.lisp)): a source stream fails once with a `stream-error` inside a `retry-read` restart. The caller sees `json-parse-error` with the stream error as its cause, takes `retry-read` from its `handler-bind`, and gets `#(1 2)`. A `type-error` from the same place reaches the caller as a `type-error`. Encoding an infinity is a `json-encode-error`.
- **Key order** (0.9.0): hash-table keys sort by code point, so U+FFFD comes before U+1F600 on every Lisp.
- **Values outside the mapping** (0.14.0, [mapping.lisp](src/mapping.lisp)): a CLOS `order` holds a keyword, a character, a structure and a `money` object. The generic `json-protocol:json-value` writes them as jzon does (`:shipped` → `"SHIPPED"`, `#\A` → `"A"`, the structure as an object of its slots, an unbound slot left out, NIL by slot type). The demo adds one method of its own, for `money`. Jzon, Yason and `:style :python` write the same bytes. A complex number has no mapping: `json-unsupported-value-error` on both backends, and the caller's `use-value` writes `[1,2]` instead.
- **Complex numbers** (0.15.0, #89): they go through their own generic, `json-protocol:json-complex-value`, which has no default method. The demo defines one next to `money` (`#c(3 -4)` → `{"re":3,"im":-4}`), and jzon, yason and `:style :python` write the same bytes. The failure path above runs with that method taken out.
- **Several texts in one file** (0.18.0, [#88](https://github.com/egao1980/json-protocol/issues/88), [decode-all.lisp](src/decode-all.lisp)): five pretty-printed texts one after another, as the yaml-test-suite `in.json` files hold them. `json-protocol:decode-all` reads them from a stream into a vector, the same on the built-in backend, Jzon and Yason. Octets work too, `{}[1]"a"` is three texts, a blank source is `#()`, `:max-depth` applies to each text and a comma between texts is a syntax error. The failure path: the second text lacks its colon, and every backend reports `json-syntax-error` at line 5, column 6 of the whole file, with no `close-document` restart. The demo's own `read-texts` offers `use-value`, and the caller's `handler-bind` gives `#()` through it.
- **HTTP bodies** (0.8.0): loading `json-protocol/http` registers `:json` with `http-protocol:register-data-codec`; `encode-http-data` and `decode-http-data` (`:auto` on `application/json`) go through `*json-backend*`.

From this directory run

```sh
cl-repo run -- sbcl --non-interactive --no-userinit \
  --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-json")' \
  --eval '(harness-demos-json:run-demos)'
```

See the [captured output](demo-output.txt).
