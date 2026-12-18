# Template demo: Mustache through template-protocol

`harness-demos-template` is a tour of **template-backend-mustache 0.3.1** on **template-protocol 0.13.0** from GHCR. Mustache source becomes template-protocol IR and renders in both compile modes.

Every result with a known answer is checked (26 checks), and the summary line reports the mismatches. Everything is in [`src/demo.lisp`](src/demo.lisp). [`demo-output.txt`](demo-output.txt) is the output of one run.

## Run

```bash
cd harness/template
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-template")' \
  --eval '(harness-demos-template:run-demos)' > demo-output.txt 2>&1
```

No network step after the packages are installed. A run takes about a second.

## What each section shows

1. **A page.** Four templates in a `make-string-loader`: `order` extends `layout` and overrides its `{{$title}}` and `{{$content}}` blocks; a section over the item list includes the `item` partial per element, indented; `layout` includes `footer`; a lambda wraps `Total: {{total}}` in `<strong>`, and its result is rendered as Mustache. `{{customer}}` is escaped, `{{{note}}}` is not. Compiled and interpreted output agree. With an empty list the inverted section shows "No items."
2. **true, false, null, missing.** `T` prints `true`, `NIL` `false` (as JS and Ruby Mustache do), `:null` and a missing name print nothing, under `:lenient` and `:strict`, compiled and interpreted. A table of `template-value-string` for the core default (`True` / `False`, the Jinja rule) and for `:mustache` (template-protocol#18).
3. **`:undefined :strict`.** The whole page renders the same as under `:lenient`, with no `template-undefined-error` (template-protocol#17: the backend's hidden stack variable is read with `:default`). Missing partials and names are still Mustache misses.
4. **Lisp data.** A plain alist is a list, so `{{#x}}` runs once per entry; `(tp:template-dict alist)` and a `template-namespace` push as one context (template-backend-mustache#2).
5. **Failures.** An unclosed `{{#items}}` signals `template-syntax-error` with the template name and line 2. `tp:get-template "receipt"` with no such template in the loader signals `template-not-found`; a `handler-bind` invokes `use-value` with a Mustache source, which is compiled in its place and rendered. A Mustache `{{> receipt}}` partial would render `""` instead, as the spec says, so the not-found path goes through `get-template`.

## Issues found

None.
