# CP437 filenames, Base64 line breaks and LEB128

The byte `#x81` represents `ü` in CP437. This example decodes the name
`für.txt` with `:cp437` and encodes it again with the alias `:ibm437`.
It checks both the text and the original seven bytes.

The second example encodes 49 bytes into 68 Base64 characters. Wrapping at
64 columns leaves four characters on the second line. It compares the
default CRLF separator with `:line-break :lf` for a PEM body and checks
that the last line has no extra newline.

The third example writes three LEB128 integers back to back, as a
WebAssembly section would: a u32 size, an s33 block type and the smallest
i64. It reads them again with their bit widths and checks every offset.
Then it decodes a u32 whose fifth octet sets bits above 2^32 and shows the
`leb128-too-large` condition with the integer's start offset.

Run from this directory with `encoding-protocol` 0.16.0 or later.

```sh
cl-repo run -- sbcl --non-interactive --no-userinit \
  --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-encoding")' \
  --eval '(harness-demos-encoding:run-demos)'
```

See [captured output](demo-output.txt).
