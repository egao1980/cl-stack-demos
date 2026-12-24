# json-partial demo: partial JSON documents

`harness-demos-json-partial` is a short tour of **json-protocol 0.16.0** ([json-protocol#93](https://github.com/egao1980/json-protocol/issues/93)) with json-backend-jzon 0.13.0, json-backend-yason 0.13.0 and serdes-protocol 0.6.0, all from GHCR. It is the JSON side of [`serdes-partial/`](../serdes-partial/), which shows the protocol surface on a toy format.

The tour is in [`src/demo.lisp`](src/demo.lisp). [`demo-output.txt`](demo-output.txt) is the output of the last run, on macOS arm64 with SBCL 2.6.11.

## Run

```bash
cd harness/json-partial
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-json-partial")' \
  --eval '(uiop:quit (if (harness-demos-json-partial:run-demos) 0 1))'
```

`run-demos` returns `NIL` if any check fails or a section stops on an error.

## What each section shows

1. **A streamed reply.** A model's tool call (`{"tool": "search", "args": {...}, "done": true}`) is cut at 13 points and each prefix goes through `decode :partial t`, on jzon and on yason. Open objects and strings are closed; a key with no value, a cut `\u` escape and the half literal `t` are dropped; `2` is kept before `25` arrives. Both backends give the same values, and `incomplete` is NIL only for the whole document.
2. **`json-syntax-error` and `close-document`.** `{"a": [1, @, 2]}` is a `json-syntax-error` (a `json-parse-error` and a `serdes-syntax-error`) at position 10, with jzon's own condition as the cause. yason now rejects `[1,]`, `[01]` and `2.` the same way. A `handler-bind` around strict `decode` calls `close-document` for truncation only: `[1, [2, 3` gives `#(1 #(2 3))`, `[1, @, 2]` still fails. With `:partial t` the `@` is a cut too (line 2, column 4).
3. **Octets, serdes, events.** Octets that end inside a UTF-8 sequence are a truncation. `serdes:decode :format :json :partial t` passes the option through. The jzon event parser with `:partial t` emits the events of the closed value.
4. **What is never closed.** `""`, `tru`, `-` and `]` stay errors with no restart. Invalid UTF-8 inside the octets is a `json-parse-error`. A depth limit still signals `json-parse-limit-error`.

## Notes

- Nothing in the demo tripped; no issues filed.
