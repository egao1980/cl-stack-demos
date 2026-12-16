# CSS demo: a classless page styled from Lisp

`harness-demos-css` loads its packages from GHCR and runs the demos below. [`demo-output.txt`](demo-output.txt) is the output of the last run. The packages and versions are in [PACKAGES.md](../PACKAGES.md).

## Run

```bash
cd harness/css
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-css")' \
  --eval '(harness-demos-css:run-demos)' > demo-output.txt 2>&1
```

## What it shows

- **css** — css-protocol 0.1.0 (H4h-0b-0) on one classless page: an html-protocol tree (header + nav, article with headings, a table with thead / tbody, a form with label / input / select / checkbox / button, a figure with an inline SVG chart and figcaption, details / summary, a code block, a footer; no `class` attribute, only `data-num` on numeric cells) and a stylesheet built with `make-rule` / `make-declaration` / `make-media-rule` / `make-keyframes-rule` / `make-supports-rule` plus a `make-css-theme` (nine `--*` colours, light and dark, `data-theme` toggle). Sources: [`src/page.lisp`](src/page.lisp), [`src/styles.lisp`](src/styles.lisp), [`src/demos.lisp`](src/demos.lisp).
  - **Demo 1** — the whole stylesheet pretty (6,029 bytes, 403 lines) and minified (4,792 bytes, 80%).
  - **Demo 2** — `scope-stylesheet` with `:prefix` (`:root` / `html` / `body` become the scope, the rest get it as an ancestor, `@media` children too, `@keyframes` untouched) and with `:scope-rule` (two `@scope` runs split by `@keyframes`, root-like selectors become `:scope`).
  - **Demo 3** — `used-rules` against the page: `.unused`, `aside`, `#sidebar`, `blockquote`, `.no-print` and the whole `@supports` block dropped; `@media print` kept for `aside, nav`; the unreferenced `@keyframes pulse` kept (at-rules without selectors always are). 67 → 61 style rules, 6,029 → 5,590 bytes pretty, 4,792 → 4,454 minified.
  - **Demo 4** — `red;}body{x:y` refused as `css-invalid-value` with `use-value` and `skip-invalid` offered; `use-value` validated again (`red;` refused, `crimson` taken); `skip-invalid` dropping a value, a property, a whole rule (bad selector) and a `@media` (bad query); each condition class; `css-string` escaping `</style>`; `compile-stylesheet` with no backend (`css-no-backend`, `use-value`).
  - **Demo 5** — the theme maps, the theme stylesheet, how OS preference and `data-theme` pick the values, a second (sepia) theme leaving every other rule byte-identical, the theme on `[data-canvas]`.
  - **Demo 6** — [`css/page.html`](page.html): the used rules inlined in `<style>` (5,590 bytes), no external URL, no class; readable in light and dark (centred 44rem column, WCAG AA contrast in both).
  - **Demos 12–14** — markup to pages ([`src/markup.lisp`](src/markup.lisp)): markdown-protocol 0.2.0 images (alt inlines, a badge inside a link, a link inside alt, `\!`); one note in Org through org-markup 0.1.0 (keywords as metadata; drawer, comment and `:noexport:` subtree dropped) giving the same AST as its markdown version; html-markdown 0.1.0 rendering it (heading ids, a URL function sending images to a CDN, `javascript:` and `data:text` dropped, `unknown-markdown-node` with `continue` / `use-value`) onto an engels page pruned to 92 of 140 rules: [`css/page-markup.html`](page-markup.html), 9,569 bytes. The [cl-blog](https://github.com/egao1980/cl-blog) generator is this pipeline plus templates and feeds.
