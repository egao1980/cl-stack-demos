# Text past U+FFFF on every Lisp

`harness-demos-text-non-bmp` shows **encoding-protocol 0.12.0** ([egao1980/encoding-protocol#37](https://github.com/egao1980/encoding-protocol/issues/37)). ABCL's `char-code-limit` is `#x10000`, so U+1F600 cannot be one character there; it used to come back cut to U+F600. Now ABCL holds it as a surrogate pair, as Java does, and every codec gives the same octets as on SBCL, CCL and ECL.

Code: [`src/demo.lisp`](src/demo.lisp). [`demo-output.txt`](demo-output.txt) is the last run on the published package, on SBCL and on ABCL.

## Run

```bash
cd harness/text-non-bmp
cl-repo run -- sbcl --non-interactive --no-userinit --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-text-non-bmp")' \
  --eval '(harness-demos-text-non-bmp:run-demos)'
# ABCL: cl-repo run -- ros -L abcl-bin +Q --eval '(require "asdf")' --eval … (same forms)
```

## What it shows

1. **This Lisp.** `code-point-string #x1F600` is 1 character on SBCL and 2 (`#xD83D #xDE00`) on ABCL; `string-code-points` sees one code point on both.
2. **Codecs.** U+1D11E and U+1F600 decoded from UTF-8, UTF-16LE/BE, UTF-32LE and GB18030 octets (Python's) and encoded back to the same octets.
3. **BOM forms and decoders.** `:utf-16` output with its BOM, `:utf-32` without a BOM read big-endian, `decode-utf-8-strict`, the incremental decoder with a sequence cut between chunks, `percent-decode` / `percent-encode`, HTML `&#x1D11E;` and `&Afr;`.
4. **Failure paths.** Shift_JIS cannot encode U+1F600 and a lone surrogate in UTF-16LE input does not decode: both `encoding-transcode-error`. An unknown encoding signals `encoding-unknown-encoding`; its `use-value` restart picks `:utf-16le`.

The source is ASCII only: ABCL 1.9.2 misreads a 4-octet UTF-8 sequence in a source file. The last line counts mismatches.
