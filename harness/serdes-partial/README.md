# serdes-partial demo: reference events and partial documents

`harness-demos-serdes-partial` is a short tour of **serdes-protocol 0.6.0** from GHCR ([serdes-protocol#47](https://github.com/egao1980/serdes-protocol/issues/47), [#48](https://github.com/egao1980/serdes-protocol/issues/48)). Two additions:

- **Reference events.** `:aliases :reference` on `make-event-parser`, `with-event-parser` and `map-events` asks for `:anchor` and `:reference` events, so an event stream can describe shared and circular values. `:replay` (default) gives the 0.5.0 events.
- **Partial documents.** `serdes-syntax-error` (a `serdes-parse-error` with position, line, column, and `eof-p`), the `close-document` restart and function, `decode` / `decode-octets :partial t` returning `(values value incomplete)`, and `:partial t` event parsers with `event-parser-incomplete`.

The protocol owns the option surface, the restart and the conditions. The closing rules belong to each format. JSON and YAML support is on its way ([json-protocol#93](https://github.com/egao1980/json-protocol/issues/93), [yaml-protocol#63](https://github.com/egao1980/yaml-protocol/issues/63), [#64](https://github.com/egao1980/yaml-protocol/issues/64)). Until then the demo registers its own small format, `:tiny`, in [`src/tiny-format.lisp`](src/tiny-format.lisp). It holds lists of integers, `&a` anchors and `*a` references, and it's written the way a backend adds both features. The tour is in [`src/demo.lisp`](src/demo.lisp). [`demo-output.txt`](demo-output.txt) is the output of the last run, on macOS arm64 with SBCL 2.6.11. That run used serdes-protocol 0.6.0 from the PR branch, before the GHCR publish; the run on the published package replaces it.

## Run

```bash
cd harness/serdes-partial
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-serdes-partial")' \
  --eval '(uiop:quit (if (harness-demos-serdes-partial:run-demos) 0 1))'
```

It makes 27 checks. `run-demos` returns `NIL` if any check fails or a section stops on an error.

## What each section shows

1. **The format.** `[1, [2, 3], 4]` decoded and as events.
2. **Reference events.** With `:replay` an alias copies the anchored list, and `&loop [1, *loop]` fails. With `:aliases :reference` the same text gives `:anchor "loop"` … `:reference "loop"`. `decode` builds from those events, so `[&x [1, 2], *x]` shares one vector and `&loop [1, *loop]` is a vector that holds itself. `:aliases :copy` is a `type-error`.
3. **Partial `decode`.** `[1, [2, 3` is a `serdes-syntax-error` at position 9 with `eof-p` true. With `:partial t` it gives `#(1 #(2 3))` and that condition. Malformed text is cut at the first bad character (`eof-p` NIL, line 2 column 3). A `handler-bind` around strict `decode` calls `(close-document c)` for truncation only and lets malformed text fail.
4. **Partial event parsers.** A strict parser gives the events up to the cut, then signals. With `:partial t` it closes the open lists, then reaches EOF, and `event-parser-incomplete` gives the condition. Those events build the same value as partial `decode`. `:partial` and `:aliases` combine.
5. **What is never closed.** Here `decode :partial t` still signals. A depth limit gives `serdes-decode-error`. A reference to an unknown anchor fails the same way. A cut before any value began is a syntax error, and no `close-document` restart is offered.

## Notes

- Nothing in the demo tripped; no issues filed.
