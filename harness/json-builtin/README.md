# json-builtin demo: JSON with no backend system

`harness-demos-json-builtin` shows **json-protocol 0.17.0** ([json-protocol#98](https://github.com/egao1980/json-protocol/issues/98)) from GHCR with neither jzon nor yason loaded. While `*json-backend*` is NIL, `decode`, `encode` and the octet functions use json-protocol's own reader and writer.

The tour is in [`src/demo.lisp`](src/demo.lisp). [`demo-output.txt`](demo-output.txt) is the output of the last run, on macOS arm64 with SBCL 2.6.11.

## Run

```bash
cd harness/json-builtin
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-json-builtin")' \
  --eval '(uiop:quit (if (harness-demos-json-builtin:run-demos) 0 1))'
```

`run-demos` returns NIL if any check fails.

## What each section shows

1. **No backend system.** jzon and yason are not loaded and `*json-backend*` is NIL. An object decodes, an alist encodes in its own order, octets round-trip, and `*json-backend*` is still NIL afterwards.
2. **Numbers.** Integers of any size; `-0`, `0.1`, `1e300` and `5e-324` read as `double-float`. Floats are written as jzon writes them (`1.0e300`, `4.9e-324`, `0.5` for `1/2`). `1e400` is a `json-parse-error`.
3. **Limits and duplicate names.** `:max-depth`, `:max-string-length` (member names count) and the 4300-digit number limit signal `json-parse-limit-error` with the limit's name. Duplicate names follow `:first`, `:last` and `:error`; the backend's own policy is `:last`.
4. **A cut reply.** A tool-call reply cut inside a string is a `json-syntax-error` at the end with no foreign cause. A `handler-bind` calls `close-document` and gets the value. `:partial t` returns the value and the cut. `[1, @]` is not a cut and offers no `close-document`.
5. **Choosing it explicitly.** `use-builtin-backend` sets `*json-backend*`; `backend-decode` works on the backend directly.

## Notes

- Nothing in the demo tripped; no issues filed.
