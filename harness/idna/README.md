# IDNA: UTS #46 ToASCII / ToUnicode

`harness-demos-idna` shows **cl-stack-idna 0.2.0** ([egao1980/cl-stack-idna#6](https://github.com/egao1980/cl-stack-idna/issues/6)): `to-ascii` / `to-unicode` follow UTS #46 the way ICU's `nameToASCII` / `nameToUnicode` do. The library's tests compare it with IdnaTestV2.txt 13.0.0 and ICU4J 67.1 (6276 of 6289 ICU rows agree; the rest need Joining_Type, [unicode-protocol#9](https://github.com/egao1980/unicode-protocol/issues/9)).

Code: [`src/demo.lisp`](src/demo.lisp). [`demo-output.txt`](demo-output.txt) is the output of the last run, on the published package.

## Run

```bash
cd harness/idna
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-idna")' \
  --eval '(harness-demos-idna:run-demos)' > demo-output.txt 2>&1
```

## What it shows

1. **ToASCII and ToUnicode.** Mapping and Punycode (`Bücher.DE`), the way back, `ß` kept (Nontransitional) or mapped to `ss` (Transitional), `。` as a label separator, the root label kept.
2. **Validity checks**, each with its `idna-error-code`: hyphens only in positions 3-4 (`a--b.com` passes, `ab--cd.example` is V2, `:check-hyphens-p nil` lets it through), label and name lengths (A4_2, A4_1), an A-label that is not Punycode (A3) and one that hides U+00A0 (V6), Bidi rules (B1, B5), ZWJ outside a virama (C2), and the opt-in CONTEXTO rules (`a·l`, `l·l`, `・`).
3. **Restarts.** `continue` from a handler collects every error (`:v2 :c2 :b1`) and still gives a result, as ICU's error flags do. `use-value` returns a fallback per name. The two restarts as the condition offers them.

Every expected value is checked; the last line counts mismatches.
