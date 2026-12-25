# CP437 filenames, Base64 line breaks, LEB128 and a Latin-1 text stream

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

The fourth example talks SMTP-style lines through `make-text-stream`
(`encoding-protocol/text-stream`) over a binary stream, in ISO-8859-1 with
CR LF line ends. `é` goes out as one octet `E9`. `€` has no ISO-8859-1
octet: the write signals `encoding-transcode-error`, and the handler picks
the `use-value` restart with `"EUR"`. Reading back, `read-line` turns CR LF
into `#\Newline`, and `read-byte` takes one raw octet between two lines.

The fifth example decodes output that arrives cut mid-character. A byte
limit stops UTF-8 inside `了`: `incomplete-tail-length` counts 2 octets and
`decode-octets … :incomplete :drop` returns the text before them. Then
UTF-16LE (with a surrogate pair for `🎵`) and Shift_JIS arrive in reads of
three octets; each read decodes with `:drop` and the held-back octets join
the next read. A stray `#xFF` is no cut: `:drop` still signals
`encoding-transcode-error`, and the handler replaces that read through the
demo's `use-value` restart.

Run from this directory with `encoding-protocol` 0.20.0 or later.

```sh
cl-repo run -- sbcl --non-interactive --no-userinit \
  --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-encoding")' \
  --eval '(harness-demos-encoding:run-demos)'
```

See [captured output](demo-output.txt).
