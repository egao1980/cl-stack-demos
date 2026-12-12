# Template demo: Jinja inheritance and include

`harness-demos-template-jinja` shows **template-backend-jinja 0.3.0** on **template-protocol 0.4.0** from GHCR: a Jinja layout, a child page and partials, rendered through the template-protocol IR in both compile modes and compared with Jinja 3.1.6's output for the same templates. Everything is in [`src/demo.lisp`](src/demo.lisp); [`demo-output.txt`](demo-output.txt) is one run.

## Run

```bash
cd harness/template/jinja
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-template-jinja")' \
  --eval '(harness-demos-template-jinja:run-demos)' > demo-output.txt 2>&1
```

## What each section shows

1. **A layout and a child page.** Five templates in a `make-string-loader`. `order.html` extends `base.html`, overrides `title` (with `super()`) and `content`, and sets `shop` at the top level. `base.html` includes the nav, repeats the title with `self.title()`, includes the first of `['promo.html', 'footer.html']` that exists, and `analytics.html` with `ignore missing`. The content includes `card.html` per item; the include sees the loop's variables. Output = Jinja 3.1.6, compiled = interpreted. The IR shows how `extends` lowers: the child's top-level set, then `(:include "base.html" :blocks …)`.
2. **List include.** With `promo.html` in the loader the list include takes it.
3. **Failures.** `template-not-found` for a missing include answered with `use-value` (a source) and with `continue`; a missing `extends` parent answered with `use-value`; a block defined twice (`template-syntax-error`, line 2, as Jinja); a template that includes itself stops at `:include-depth 64` (`template-limit-exceeded`); `include … without context` is refused, naming template-protocol#24.

## Issues found

- template-protocol#21: a plain include inside a block override runs with the includer's overrides (unbounded recursion when the partial defines the same block); no default `:include-depth` in the core.
- template-protocol#22: unscoped blocks; #23: `self.name()` of an ancestor-only block, `super()` with no parent; #24: include without context, macros visible to includes.
