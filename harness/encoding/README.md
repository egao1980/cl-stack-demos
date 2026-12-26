# CP437 filenames, Base64 line breaks, LEB128 and text streams (Latin-1, GB18030, Big5, Shift_JIS, UTF-16, BOM forms, locale defaults), replacement characters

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

The sixth example uses `make-text-stream` with multi-octet charsets
(encoding-protocol 0.21.0), as a child process's pipe in a non-UTF-8 locale
would need. Two GB18030 lines with CR LF (one with `𠀀`, which GBK lacks)
are written and read back with `read-line`; the octets equal `encode`.
On Big5, `read-char` takes the two octets of `中`, `unread-char` puts them
back and `read-byte` then gets the first one. In UTF-16LE the CR LF line
end is `0D 00 0A 00`. Failure paths: Shift_JIS `61 81 20 62` signals
`encoding-transcode-error` for the bad lead `81`, the handler picks
`use-value #\?`, and the space after it is read again (`"a? b"`).
Writing `5€円` in Shift_JIS signals for `€`; `continue` drops it, and
the file gets `35 89 7E`.

The seventh example uses the BOM forms `:utf-16` / `:utf-32`
(encoding-protocol 0.22.0), as files from Windows tools come. Writing
`résumé 🎵` with CR LF puts the BOM `FF FE` first, then little-endian,
the same octets `encode` gives. Reading takes the BOM and does not return
it; `FE FF` reads big-endian, and UTF-32 without a BOM reads big-endian as
`decode` does. Failure path: `encode` refuses a lone surrogate (U+D800) in
UTF-16LE with `encoding-transcode-error`, as Python does, and the handler's
`use-value` puts U+FFFD in its place (`61 00 FD FF 62 00`).

The eighth example leaves `:encoding` and `:line-end` out of
`make-text-stream` (encoding-protocol 0.23.0): under a windows-1251 / CR LF
locale the line `Привет` goes out as six octets and `0D 0A`, while `encode`
stays UTF-8. Reading a damaged mail body with `decode … :replacement`
(0.24.0) keeps the good text around a stray `81` in windows-1252 and in
Shift_JIS; NIL drops it. Failure paths: a reader that handles only
`stream-error` catches ill-formed UTF-8 from a text stream and continues, and
an `:end` past the fill pointer of a receive buffer signals `type-error`
in place of decoding the old octets behind it. A text stream made with
`:replacement` (0.26.0) reads `61 FF 62` as `"a?b"`, or `"ab"` with NIL, with
no handler, and writes `5€` to ISO-8859-1 as `35 3F`. Failure path: with
U+FFFD, which ISO-8859-1 lacks too, the write signals and `use-value` puts
`EUR` there.

Run from this directory with `encoding-protocol` 0.26.0 or later.

```sh
cl-repo run -- sbcl --non-interactive --no-userinit \
  --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-encoding")' \
  --eval '(harness-demos-encoding:run-demos)'
```

See [captured output](demo-output.txt).
