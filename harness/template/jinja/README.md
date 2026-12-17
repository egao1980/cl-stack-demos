# Template demo: Jinja inheritance, include and imports

`harness-demos-template-jinja` shows **template-backend-jinja 0.11.0** on **template-protocol 0.12.0** and **i18n-protocol 0.2.0** from GHCR: a Jinja layout, a child page and partials, rendered through the template-protocol IR in both compile modes and compared with Jinja 3.1.6's output for the same templates. Everything is in [`src/demo.lisp`](src/demo.lisp); [`demo-output.txt`](demo-output.txt) is one run.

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
2b. **Imports.** `forms.html` is a macro library. `user.html` extends the layout named in the render data (`{% extends layout %}`), imports the library as a module (`forms.fieldset`, `forms.input`, `forms.version`) and by `from 'forms.html' import input as i, field`, passes the imported `i` to its own `row` macro as a value, and fills call blocks on both (`{% call forms.fieldset(…) %}`, `{% call field(…) %}`). Output = Jinja 3.1.6, compiled = interpreted. `_token` and missing names are not exported. The IR shows the lowering: `(:set "forms" (:import …))`, the hidden `" m1"` module of the from-import, `(:call (:get (:var "forms") "fieldset") …)`.
3. **Blocks (0.5.0).** `help.html` overrides only `content` of `layout.html` and calls `self.brand()`, a block only the layout defines. It includes `tip.html` twice: `without context` (globals only: `range` works, no render data, no child sets) and with context. `loops.html`: a plain `block` in a loop sees only top-level names (`[][]`), `block scoped` the loop variable (`[1][2]`). Output = Jinja 3.1.6, compiled = interpreted. The IR shows `(:block-ref "brand")`, `(:include "tip.html" :with-context nil)` and `:inherit-blocks nil`.
3b. **Name lookup (0.6.0).** `catalog.html` defines `price` and `badge` and includes `line.html` per item; the partial calls the includer's macros by name (`(:call-name "price" …)`: the variable, then the global) and never sees the loop (`:hide ("loop")`, `loop passed: False`). `shadow.html` is included in a loop whose target is `badge`: the local wins over the macro, so only `price` is passed. Output = Jinja 3.1.6, compiled = interpreted. `oops.html` calls `nope()`, which is neither a variable nor a global: `template-undefined-error` naming `nope` (Jinja: UndefinedError), answered with `use-value`.
4. **Failures.** `template-not-found` for a missing include answered with `use-value` (a source) and with `continue`; a missing `extends` parent answered with `use-value`; a block defined twice (`template-syntax-error`, line 2, as Jinja); a template that includes itself stops at `:include-depth 64` (`template-limit-exceeded`). A missing import answered with `use-value` (a macro source) and with `continue` (the module is undefined, the page tests `w is defined`); a from-import of a private name is a syntax error, as in Jinja. `super()` in a block with no parent block signals `template-undefined-error` naming the block with Jinja's message, now from template-protocol 0.7.0 itself (no front-end workaround); `continue` renders nothing.
5. **i18n (0.8.0).** `jinja2.ext.i18n` with newstyle gettext. One shop page compiled once (`make-jinja-environment :i18n t`) and rendered with a German and a Russian in-memory catalog bound per render (`with-catalog`): `{% trans "page" %}` (a context string), `{% trans user=name %}`, `{% trans count=items|length %}…{% pluralize %}…` with 1, 3, 5 and 21 items (Russian: товар / товара / товаров), `pgettext('verb' / 'noun', 'Order')`, and `_()` of a message the Russian catalog lacks (the msgid, as gettext). Output = Jinja 3.1.6 (`tools/gen_i18n.py` → `i18n-expected.sexp`), compiled = interpreted. The catalog fixed in the environment (`:catalog`) with `ngettext` / `npgettext`. Failures: `{% trans %}` in a plain environment is a syntax error (i18n is opt-in); no catalog anywhere is a `template-render-error` whose cause is `i18n-catalog-error`, answered with `use-value`; `translate` of a missing key signals `i18n-missing-message`, answered with `use-value`.
6. **center, keyword keys, the render's value budget (0.11.0 on template-protocol 0.12.0).** `item.name|center(8)` (CPython's odd-margin rule) and a `for` over a `template-dict` with keyword keys (`k == 'role'` is true: the key is its name), both = Jinja 3.1.6, compiled = interpreted. `range(1000)|map('string')|map('indent', 400, true)|map('length')|sum` builds 1000 values each under `:value-size 1000`; under `:total-value-size 100000` the render stops with `template-limit-exceeded` naming `:total-value-size` (the untrusted presets: 64M), and `continue` lifts it for that render, giving Jinja's `402890`.

## Issues found

- Fixed in template-protocol 0.7.0 / template-backend-jinja 0.6.0: template-protocol#30–#32, template-backend-jinja#17 (the last Jinja corpus gap, an included template calling the includer's macro).
- Fixed in template-protocol 0.6.0 / template-backend-jinja 0.5.0: #21–#24 and #27 below.

- template-protocol#27: calling an undefined name from a from-import is a render error with a NIL message slot (Jinja: UndefinedError).

- template-protocol#21: a plain include inside a block override runs with the includer's overrides (unbounded recursion when the partial defines the same block); no default `:include-depth` in the core.
- template-protocol#22: unscoped blocks; #23: `self.name()` of an ancestor-only block, `super()` with no parent; #24: include without context, macros visible to includes.
