# Template demo: HTML-aware Jinja, markup and nodes emitters

`harness-demos-template-html` shows **template-backend-html 0.4.0** (template-protocol milestone T2) from GHCR, on template-backend-jinja 0.9.0, template-protocol 0.10.0, html-protocol 0.4.0, policy-protocol 0.5.0 and i18n-protocol 0.2.0, all from GHCR. Everything is in [`src/demo.lisp`](src/demo.lisp); [`demo-output.txt`](demo-output.txt) is one run.

## Run

```bash
cd harness/template/html
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-template-html")' \
  --eval '(harness-demos-template-html:run-demos)' > demo-output.txt 2>&1
```

## What each section shows

1. **One `:jinja-html` page through the markup emitter.** A macro, a `{% set %}` capture, a loop with a conditional `checked` attribute, hostile comment text and a hostile user name, a `safe-html` value from the data, `|safe` in the template, `|tojson` in an attribute. Each `{{ … }}` is escaped for where it stands: text through `escape-text`, attribute values through `escape-attribute`. Literal markup (`&amp;`, `&copy;`) is written once. Compiled = interpreted.
2. **The same page through the html-protocol nodes emitter.** The result is an `html-document`: `select` finds the two comments, attribute values hold the raw data, the bio stays a `safe-html` node, and `serialize` gives the markup emitter's output byte for byte.
3. **Escaping by position.** One string and one `safe-html` value in text and attribute positions, and the structural IR the HTML-aware mode builds (`:element`, `:attr` parts, `(:value … :as :attr)`).
4. **The XML markup emitter** on raw IR: an SVG with empty elements written `<circle …/>`.
5. **Failures.** An element left open inside `{% if %}`: `template-syntax-error` at compile time, at the line and column of the open `<p>`. Plain Jinja (text-only IR) given to the nodes emitter: `template-unsupported-emitter` (reason `:text-only`), answered with the `use-value` restart (`:html-markup`), so the template renders with autoescaping.
6. **URL attributes (0.2.0).** A list of user links through `href="{{ l.url }}"`. With the default policy (http, https, mailto; relative URLs allowed) a hostile `javascript:` link, the `JaVaScRiPt:` with a leading control character, the entity-encoded colon, `data:` and `tel:` become `#unsafe-url`; the https link (with `&` escaped) and the relative link stay. An environment made with `:url-policy (make-url-policy :schemes '("https" "tel"))` keeps `tel:` and refuses plain `http:`. A policy-protocol policy that reads the context allows `data:` in `<img src>` only. `|safe_url` is trusted, `|safe` (markup) is not. The failure path: `unsafe-url` is signalled, a `handler-bind` logs it and answers `use-value` with `about:blank`; `url-decision` gives the policy's decision and `policy-proof-text` says why.
7. **Other 0.2.0 fixes.** A duplicate attribute (the first wins), a macro call inside an attribute value (escaped once as attribute text), `safe-html ~ text` with Jinja `Markup` semantics.
8. **New in 0.3.0.** (a) Hand-written IR, no Jinja: a `:for` over links with `href` and `title` from data. The URL check now runs in the emitters (`emitter-attribute-value`), so the `javascript:` and ` VBScript:` links become `#unsafe-url` through the markup emitter (compiled and interpreted) and the nodes emitter, while `title` keeps the text. The failure path: `unsafe-url` from IR, answered with `use-value`. (b) `safe-html + str`, `str + safe-html` and `~` follow Jinja's `Markup` (the plain side escaped, the result stays markup), through `template-add` / `template-concat`; `safe-html + 3` is a `template-render-error`, as in Jinja. (c) A `template-syntax-error` after a two-line `{# … #}` comment points at the open `<p>` (line 3, column 3): positions come from the Jinja text map.
9. **New in 0.4.0: i18n under `:jinja-html`** (template-backend-html#11, template-backend-jinja#26, template-protocol#41). (a) `make-jinja-html-environment :catalog C` alone turns `jinja2.ext.i18n` on. A shop snippet with `_('Hello %(User)s!', User=user)` (a capitalised keyword name, Python `**kwargs`), a `trans` with `pluralize`, markup and `&` in the German translations: the translation is written as is, the hostile user name escaped, output = Jinja 3.1.6 with autoescape, compiled = interpreted. (b) A macro named `_` wins over the i18n global, as in Jinja. (c) template-protocol 0.10.0 `:rest-keywords t` on an environment global: `summary(Total=3, user_id=7, Note='<x>')` gets one string-keyed table, names as written. (d) Failure path: no catalog anywhere, `template-render-error` with cause `i18n-catalog-error`, answered with `use-value`. (e) `:catalog` with `:i18n nil` is refused with an error instead of being ignored.
