# cl-idna: UTS #46 rev 33 on Unicode 18.0.0

`harness-demos-cl-idna` shows **cl-idna 0.2.0** ([egao1980/cl-idna#7](https://github.com/egao1980/cl-idna/issues/7)): `to-ascii` / `to-unicode` follow UTS #46 revision 33 with the 18.0.0 tables of cl-unicode 0.3.2. The library's tests pass every line of IdnaTestV2.txt 18.0.0 (toUnicode, toAsciiN, toAsciiT) and agree with ICU4C 79.1 `uidna_*` on 40 host names. quri 0.8.0 uses it for host encoding, with the browser flags.

Code: [`src/demo.lisp`](src/demo.lisp). [`demo-output.txt`](demo-output.txt) is the output of the last run, on the published package.

## Run

```bash
cd harness/cl-idna
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-cl-idna")' \
  --eval '(harness-demos-cl-idna:run-demos)' > demo-output.txt 2>&1
```

## What it shows

1. **The cl-idna#7 bugs, fixed.** `a_b.com` is U1 (STD3 is a check on ASCII, the 16.0+ tables have no STD3 statuses) and passes with `:use-std3-ascii-rules-p nil`; `xn--mnchen-3ya.de` decodes; `½` maps to `1⁄2` and `ﬀ` to `ff`.
2. **UTS #46 processing.** Mapping and Punycode, `ß` kept (Nontransitional) or `ẞ` to `ss` (Transitional), ZWNJ allowed between Arabic letters (CONTEXTJ with cl-unicode's new `joining-type`) and refused between Latin ones (C1), Bidi (B5, B6), V2, P4, A4_2.
3. **Restarts.** `continue` gives the UTS #46 result with every status code; `use-value` returns a fallback per name.
4. **quri 0.8.0** host encoding with the WHATWG URL "domain to ASCII" flags ([cl-stack#872](https://github.com/egao1980/cl-stack/issues/872)): URL strings, octets, a Persian host; `ab_ü.com`, a leading hyphen and a trailing dot are accepted as browsers do; ZWNJ between Latin letters, Bidi and a forbidden code point signal `quri:uri-invalid-host` with the UTS #46 codes; `continue` and `use-value` on it.

Every expected value is checked; the last line counts mismatches.
