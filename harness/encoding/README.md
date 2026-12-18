# CP437 filenames and Base64 line breaks

The byte `#x81` represents `ü` in CP437. This example decodes the name
`für.txt` with `:cp437` and encodes it again with the alias `:ibm437`.
It checks both the text and the original seven bytes.

The second example encodes 49 bytes into 68 Base64 characters. Wrapping at
64 columns leaves four characters on the second line. It compares the
default CRLF separator with `:line-break :lf` for a PEM body and checks
that the last line has no extra newline.

Run from this directory with `encoding-protocol` 0.14.0 or later.

```sh
cl-repo run -- sbcl --non-interactive --no-userinit \
  --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-encoding")' \
  --eval '(harness-demos-encoding:run-demos)'
```

See [captured output](demo-output.txt).
