# Unicode 18.0.0 on the portable backend

`harness-demos-unicode-cl-unicode` shows **unicode-backend-cl-unicode 0.2.4** on **cl-unicode 0.3.0** (egao1980 fork, Unicode 18.0.0 data; [cl-stack#864](https://github.com/egao1980/cl-stack/issues/864), [unicode-backend-cl-unicode#12](https://github.com/egao1980/unicode-backend-cl-unicode/issues/12)). cl-unicode used to ship Unicode 13.0.0 data with no emoji properties.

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
4. **IDNA.** `bücher.de`, fullwidth letters mapped; under UTS #46 for 16.0+ STD3 is a validity check, so `a_b.com` signals `unicode-idna-error`. A `handler-bind` invokes the demo's `retry-without-std3` restart for `⑴.com`, giving `(1).com`.
5. **cl-unicode 0.3.0.** Names derived by rule (CJK Ext J, Tangut, Jurchen, Small Seal) both ways ([#24](https://github.com/egao1980/unicode-backend-cl-unicode/issues/24)); `cl-unicode:quick-check` (`:yes` / `:no` / `:maybe`, [#25](https://github.com/egao1980/unicode-backend-cl-unicode/issues/25)); an unknown form signals `unicode-error`, and a `handler-bind` invokes the caller's `use-value` restart; ns per call of `general-category`, `script`, `combining-class` on the two-stage tables ([#22](https://github.com/egao1980/unicode-backend-cl-unicode/issues/22)).
6. **POSIX blank.** `blank-p` follows UTS #18 Annex C (`gc=Zs` plus TAB, as ICU): true for SPACE, TAB, NBSP, U+3000; false for LF and `A` ([#26](https://github.com/egao1980/unicode-backend-cl-unicode/issues/26)).

The source is ASCII only. The last line counts mismatches.
