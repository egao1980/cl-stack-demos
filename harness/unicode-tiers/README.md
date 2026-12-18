# Unicode: which backend you get, and why

`harness-demos-unicode-tiers` shows **cl-stack-unicode 0.1.0** and the backend registry of **unicode-protocol 0.2.0** ([cl-stack#932](https://github.com/egao1980/cl-stack/issues/932)). A library depends on `cl-stack-unicode` and gets the best backend this Lisp has. Tiers, best first:

1. `:cl-stack`: `unicode-backend-icu` (ICU 79 through cl-stack-icu), or `unicode-backend-icu4j` on ABCL.
2. `:native`: `unicode-backend-sbcl` (SBCL's own tables).
3. `:pure-lisp`: `unicode-backend-cl-unicode`.

Each backend registers itself when it loads. With `*unicode-backend*` left NIL, every call goes to the best available backend that has the capability it needs. `*unicode-backend-preference*` reorders. An explicit backend never falls through.

Code: [`src/demo.lisp`](src/demo.lisp). [`demo-output.txt`](demo-output.txt) is the last run on the published packages.

## Run

```bash
cd harness/unicode-tiers
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-unicode-tiers")' \
  --eval '(harness-demos-unicode-tiers:run-demos)' > demo-output.txt 2>&1
```

The demo also loads the two lower tiers so it can compare them. A library needs only `cl-stack-unicode`.

## What it shows

1. **The choice.** Tier order, the registered backends best first with tier and capabilities, and the default per capability (`:properties`, `:casefold`, `:idna`, `:breaks`).
2. **Three tiers, same questions.** Casefold of `Straße`, simple casefold of `ß` (no simple fold, so it stays `ß`; cl-unicode answers `s`, [unicode-backend-cl-unicode#40](https://github.com/egao1980/unicode-backend-cl-unicode/issues/40)), Word_Break of `'`, East_Asian_Width of `あ` (cl-unicode has no EAW data: `nil`, [#41](https://github.com/egao1980/unicode-backend-cl-unicode/issues/41)), `idna-map` of Greek and fullwidth letters, the Map step leaving `E` + U+0301 alone, and `idna-name-to-ascii`. SBCL has no IDNA: `unicode-unsupported`.
3. **Preference.** Binding `*unicode-backend-preference*` sends calls to cl-unicode for a while.
4. **Failure paths.** U+2488 is disallowed: `unicode-idna-error`; `continue` keeps it, `use-value` gives a fallback name; an explicit SBCL backend asked for IDNA signals instead of falling through.
