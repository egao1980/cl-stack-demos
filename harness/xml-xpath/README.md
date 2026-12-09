# XML demo: XPath 1.0 over a namespaced catalogue

`harness-demos-xml-xpath` is a tour of **xml-protocol 0.3.1**'s XPath 1.0 on xml-backend-native 0.1.2 from GHCR: the lxml `.xpath()` job behind the [Python to Common Lisp](https://egao1980.github.io/python-to-cl/) XML page.

The document is a book catalogue with a default namespace (`urn:books`) and two prefixes (`dc:`, `p:`). Every result with a known answer is checked (29 checks). [`demo-output.txt`](demo-output.txt) is the last run, on macOS arm64 with SBCL 2.6.11.

## Run

```bash
cd harness/xml-xpath
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-xml-xpath")' \
  --eval '(harness-demos-xml-xpath:run-demos)' > demo-output.txt 2>&1
```

Section 4 runs [`python/lxml_check.py`](python/lxml_check.py) with `uv run --with lxml`; without `uv` it prints why and the check counts a mismatch.

## What each section shows

1. **`xpath-select`.** `//book` finds nothing (XPath 1.0 has no default namespace); with the `b` prefix: a child predicate, `following::` from the second book, `preceding-sibling::` with `@id`, `$since` / `$lang` variables, and a node-set variable.
2. **`xpath-value`.** `count`, `string`, `boolean`, `sum`, `concat`, a comparison, and `:as :number` / `:string` / `:boolean`, each with its type keyword. One `xpath-compile`d expression reused for three `$y` values.
3. **Restarts.** An unbound prefix `x:` fixed by `use-value "urn:books"`; the same prefix used twice in one expression is signalled once. An unbound `$currency` fixed by `use-value "USD"`: the handler runs once for the whole evaluation, not once per `p:price` node ([xml-protocol#20](https://github.com/egao1980/xml-protocol/issues/20), fixed in 0.3.1). `xpath-expression-variables` lists the free variables; `store-value "EUR"` writes into the caller's `equal` hash table, and a second run with the same table needs no handler. Syntax, unknown-function and type errors.
4. **lxml side by side.** 12 expressions through lxml 6.2.1 / libxml2 2.14.6: 10 agree. The 2 that differ are `string()` of a number.
5. **`string(0.1 + 0.2)`.** XPath 1.0 section 4.2 wants as many digits as tell the double apart: `"0.30000000000000004"`; libxml2 prints 15 digits, `"0.3"`. Also `1 div 3`, infinities, NaN, `-0`, and `1e0` (no exponents in XPath 1.0: a syntax error).

Parity (xml-protocol's own tests, `tests/xpath-parity.sexp`, 451 cases recorded from lxml): 438 agree; 13 follow the XPath 1.0 text where libxml2 departs.
