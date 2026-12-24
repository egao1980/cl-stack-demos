# serdes-events demo: the same events for `:json` and `:yaml`

`harness-demos-serdes-events` is a short tour of **yaml-protocol 0.12.0** from GHCR ([yaml-protocol#47](https://github.com/egao1980/yaml-protocol/issues/47), [#63](https://github.com/egao1980/yaml-protocol/issues/63), [#64](https://github.com/egao1980/yaml-protocol/issues/64)). YAML now has a serdes-protocol event parser, so `map-events`, `with-event-parser` and `parse-next-event` work with `:format :yaml` as they do with `:format :json` (here through json-backend-jzon). Everything is in [`src/demo.lisp`](src/demo.lisp). [`demo-output.txt`](demo-output.txt) is the output of the last run, on macOS arm64 with SBCL 2.6.11 (load messages cut).

## Run

```bash
cd harness/serdes-events
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-serdes-events")' \
  --eval '(uiop:quit (if (harness-demos-serdes-events:run-demos) 0 1))'
```

It makes 33 checks. `run-demos` returns `NIL` if any check fails or a section stops on an error.

## What each section shows

1. **The same events.** A service config as JSON and as YAML, events side by side: equal. `numbers-in`, written once against events, gives `(8080 250.5d0)` for both.
2. **Pulling.** `find-key` pulls events until it has the value under a top-level key and stops (5 calls for `"port"`). After the end every call gives `NIL`.
3. **What only YAML has.** An alias replays the anchored node and `<<` gives the merged mapping, so the events equal those of the JSON with copies written out. Several documents come back to back. Core tags resolve, others are dropped. Non-string keys become their text.
4. **Errors.** Nesting past `:max-depth` is `yaml-parse-limit-error`, also a `json-parse-limit-error`. One `handler-bind` serves both formats and doubles the limit through the caller's `retry-deeper` restart (the event parser has none of its own). A recursive alias is `yaml-parse-error` in the default replay mode; broken text is `yaml-syntax-error`.
5. **Reference events.** `:aliases :reference` gives `(:anchor name)` before an anchored node and `(:reference name)` at each alias, so `&loop [1, *loop]` is a finite stream. `rebuild`, a small consumer with a name table, gets the same sharing as `decode` (and the cycle). Keys stay key strings and `<<` merges stay expanded.
6. **Partial documents.** Grammar errors are `yaml-syntax-error`, also a `json-syntax-error` and a `serdes-syntax-error` (`eof-p`, position). `decode :partial t` closes what is open at the cut by YAML rules (`{a: 1, b` → `{"a":1,"b":null}`, `[tru` → `["tru"]`) and returns the error as a third value. `decode-all` keeps the whole documents; the event parser takes `:partial t` and `event-parser-incomplete` reports the error. Failure path: a `handler-bind` outside strict `decode` takes the `close-document` restart; for `]` nothing began, so there is no restart and the error unwinds. An unknown alias is never closed.

## Notes

- The YAML parser composes the whole text when it is made, then walks that tree. Events come one at a time, but memory is that of `decode`.
- On the event path, errors are the backend's own conditions for both formats. serdes-protocol wraps errors in `serdes-decode-error` only in `decode` / `encode`.
- Nothing in the demo tripped; no issues filed.
