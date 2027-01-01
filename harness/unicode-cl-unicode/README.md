# Unicode 18.0.0 on the portable backend

`harness-demos-unicode-cl-unicode` shows **unicode-backend-cl-unicode 0.8.0** on **cl-unicode 0.3.6** (egao1980 fork, Unicode 18.0.0 data; [cl-stack#864](https://github.com/egao1980/cl-stack/issues/864), [unicode-backend-cl-unicode#12](https://github.com/egao1980/unicode-backend-cl-unicode/issues/12)). cl-unicode used to ship Unicode 13.0.0 data with no emoji properties.

Code: [`src/demo.lisp`](src/demo.lisp). [`demo-output.txt`](demo-output.txt) is the last run on the published packages.

## Run

```bash
cd harness/unicode-cl-unicode
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-unicode-cl-unicode")' \
  --eval '(harness-demos-unicode-cl-unicode:run-demos)'
```

The first load builds cl-unicode's tables from its data files (a few seconds).

## What it shows

1. **New characters.** Name, script and age of characters from 15.0 to 18.0 (U+0558, Garay, U+1C89, U+1FAE8); `downcase` of the 16.0 pair U+1C89 / U+1C8A.
2. **Emoji.** The backend now has the `:emoji` capability: `extended-pictographic-p`, `emoji-p`, `emoji-presentation-p` on five characters.
3. **Case.** Full SpecialCasing (`Straße` → `STRASSE`, `ﬁsh` → `FISH`), Greek final sigma at word ends, titlecase at UAX #29 word starts; a ZWJ emoji sequence stays one word (WB3c).
4. **IDNA.** `bücher.de`, fullwidth letters mapped; under UTS #46 for 16.0+ STD3 is a validity check, so `a_b.com` passes by default and signals `unicode-idna-error` with `:std3`. `:check-bidi` and `:check-contextj` are also opt-in ([unicode-protocol#14](https://github.com/egao1980/unicode-protocol/issues/14)). A `handler-bind` invokes the demo's `retry-without-std3` restart for `⑴.com`, giving `(1).com`.
5. **cl-unicode 0.3.0.** Names derived by rule (CJK Ext J, Tangut, Jurchen, Small Seal) both ways ([#24](https://github.com/egao1980/unicode-backend-cl-unicode/issues/24)); `cl-unicode:quick-check` (`:yes` / `:no` / `:maybe`, [#25](https://github.com/egao1980/unicode-backend-cl-unicode/issues/25)); an unknown form signals `unicode-error`, and a `handler-bind` invokes the caller's `use-value` restart; ns per call of `general-category`, `script`, `combining-class` on the two-stage tables ([#22](https://github.com/egao1980/unicode-backend-cl-unicode/issues/22)).
6. **POSIX blank.** `blank-p` follows UTS #18 Annex C (`gc=Zs` plus TAB, as ICU): true for SPACE, TAB, NBSP, U+3000; false for LF and `A` ([#26](https://github.com/egao1980/unicode-backend-cl-unicode/issues/26)).
7. **Identifiers.** cl-unicode 0.3.1 drops the whole `(from . to)` exclusion ranges, so `xid-start-p` / `xid-part-p` are false for U+309C and U+FC63 (still `:id-start`), U+FF9F is XID_Continue only, and Default_Ignorable_Code_Point is false for U+0601, U+FFFA, U+13430, as in ICU ([#30](https://github.com/egao1980/unicode-backend-cl-unicode/issues/30), upstream [edicl/cl-unicode#46](https://github.com/edicl/cl-unicode/issues/46)).
8. **IDNA conformance.** 0.3.0 hands UTS #46 to cl-idna 0.2.0, which agrees with all 6396 lines of IdnaTestV2.txt 18.0.0 ([#34](https://github.com/egao1980/unicode-backend-cl-unicode/issues/34), [#16](https://github.com/egao1980/unicode-backend-cl-unicode/issues/16)). `xn--mnchen-3ya.de` decodes; `xn--0` now signals (0.2.5 took any character as a Punycode digit); a Hebrew + Latin label fails Bidi rule B2 with `:check-bidi`; `a` ZWJ `b` fails with `:check-contextj`; a 64-letter label passes unless `:verify-dns-length`; a `handler-bind` invokes `continue` on `a_b.com` with `:std3` and gets the UTS #46 result.

9. **Breaks** (0.8.0, [#49](https://github.com/egao1980/unicode-backend-cl-unicode/issues/49)). `map-breaks` cuts a text into grapheme clusters and words by UAX #29: a letter with its accent, a family emoji, two flags, a Devanagari conjunct, `can't jump 32.3`. `backend-break-kinds` answers `(:grapheme :word)`. `:line` signals `unicode-unsupported`, and a `handler-bind` invokes the demo's `use-whole-text` restart.

The source is ASCII only. The last line counts mismatches.
