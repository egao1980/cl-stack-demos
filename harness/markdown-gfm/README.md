# Markdown demo: a GFM note, parsed, written and parsed again

`harness-demos-markdown-gfm` runs **markdown-protocol 0.6.0** from GHCR on one release note that uses every GFM extension: a setext heading, a task list with a struck-out item, a footnote, a `www.` autolink and a table with three alignments. It is the Python-Markdown / markdown-it-py job on the [Python to Common Lisp](https://egao1980.github.io/python-to-cl/) markdown page.

Everything is in [`src/demo.lisp`](src/demo.lisp). [`demo-output.txt`](demo-output.txt) is the output of the last run, on macOS arm64 with SBCL 2.6.11, home and temp paths replaced by `~` and `<tmp>`.

## Run

```bash
cd harness/markdown-gfm
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-markdown-gfm")' \
  --eval '(harness-demos-markdown-gfm:run-demos)' > demo-output.txt 2>&1
```

No network after install; under a second. `run-demos` returns `NIL` when one of its 11 checks fails or a section stops on an error.

## What each section shows

1. **Parse.** `(parse-markdown note :extensions +gfm-extensions+)` and the AST, block by block: `(:heading 1 …)` from `===`, `(:checkbox t)` / `(:checkbox nil)` as the first inline of each task item, `(:strike …)`, `(:footnote-ref "spec" 1)`, `(:table (:left :right :center) …)`, `www.commonmark.org` as a link to `http://www.commonmark.org`, and the closing `(:footnotes …)` block. The same text with `:extensions ()` (plain CommonMark) for contrast: the table becomes a paragraph and the footnote definition stays text.
2. **Round trip.** `write-markdown` of that AST (ATX heading, normalised table, the autolink written as `[www…](http://…)`), parsed again with the same extensions: `EQUAL` to the first AST, and writing it again gives the same text.
3. **Letters and punctuation of other scripts** ([markdown-protocol#12](https://github.com/egao1980/markdown-protocol/issues/12)). A link label finds its definition by Unicode case folding: Greek, Cyrillic, `ẞ` and `SS`. A quotation mark counts as punctuation next to `*`. Since 0.6.0 this comes from unicode-protocol and is the same on every Lisp.
4. **Conformance**, the library's own test numbers: CommonMark 0.31.2 spec 652 / 652, cmark-gfm extension examples 23 / 23, markdown-it-py + mdit-py-plugins on GFM extras 34 / 38 (the 4 differences follow GFM), and the writer round trip over all three corpora.

## Issues found

None.
