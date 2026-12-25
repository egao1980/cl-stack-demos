# ICU calls: cl-stack-icu 79.1.5

`harness-demos-icu-calls` shows what [cl-stack-icu](https://github.com/egao1980/cl-stack-icu) 79.1.4 and 79.1.5 added for the ICU backends: [#24](https://github.com/egao1980/cl-stack-icu/issues/24) (MF2 with non-ASCII text), [#25](https://github.com/egao1980/cl-stack-icu/issues/25) (shared call helpers), [#19](https://github.com/egao1980/cl-stack-icu/issues/19) (`uidna-error`) and [#28](https://github.com/egao1980/cl-stack-icu/issues/28) (the whole text, `foreign-uchars`, a size guess).

Code: [`src/demo.lisp`](src/demo.lisp). [`demo-output.txt`](demo-output.txt) is the output of the last run, on the published package.

## Run

```bash
cd harness/icu-calls
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-icu-calls")' \
  --eval '(harness-demos-icu-calls:run-demos)' > demo-output.txt 2>&1
```

The natives and the grovel output come with the package: no C toolchain.

## What it shows

1. **MF2 with non-ASCII text.** Czech patterns and arguments come out whole; 79.1.3 passed character counts where the shim wanted UTF-8 bytes and cut them short. MF2 wraps each placeholder in FSI … PDI.
2. **`with-uchars` + `call-with-uchar-output`.** `u_strToUpper` / `u_strToLower` in a few lines: Turkish dotted and dotless i, German ß growing to SS (the output is longer than the input), a Deseret letter outside the BMP.
3. **A failure.** `with-icu-error` gives a zeroed error slot and checks it after the call. A bad argument and an MF2 syntax error signal `icu-error` naming the call; the caller's `use-value` restart supplies a fallback.
4. **IDNA error bits by name.** `uidna_nameToASCII`'s `UIDNAInfo.errors` decoded with the `uidna-error` cenum: leading and trailing hyphens, an A-label ICU rejects, a ZWJ outside a virama.

5. **79.1.5: the whole text, a kept buffer, a size guess.** A NUL inside the text survives case mapping and a lone surrogate reaches ICU as one UChar (79.1.4 stopped at the NUL and refused the surrogate). A word break iterator reads a `foreign-uchars` buffer, freed after `ubrk_close`. `call-with-uchar-output` with a capacity that fits makes one ICU call; one too small makes a second at ICU's size; a failure on the guessed call is still an `icu-error` answered by `use-value`.

Every value is checked; the last line counts mismatches.
