# 24-bit integers, variable-length quantities and float bits

`harness-demos-binary` uses `pack-integer`, `unpack-integer`, `encode-vlq`, `decode-vlq`, `float-bits`
and `bits-float` of `binary-protocol` 0.3.0, for fields that Python's `struct` format language has no code for.

- **A MIDI track.** Three tempo events are written and read back: the delta time is a variable-length
  quantity, the tempo a 24-bit integer.
- **Damaged quantities.** One is cut by the end of the file, one by the end of its chunk (`:end`), and a
  run of 1000 continuation bytes stops at the 4-byte limit. Each error names the offset.
- **PCM samples.** Signed 24-bit little-endian samples, as in a WAV file. A sample out of range is
  clipped through the `use-value` restart.
- **The bits of a float.** Halves, singles and doubles as integers, with infinity, `-0.0`, a subnormal and a
  NaN that carries a payload. All 65536 halves come back unchanged.
- **CBOR and Avro.** The same NaN through `cbor-protocol` 0.2.1 (big-endian) and `avro-protocol` 0.3.2
  (little-endian). Both used to work with floats on SBCL only. A number too large for an Avro float is an
  `avro-encode-error`.

## Run

```sh
cd harness/binary
cl-repo run -- sbcl --non-interactive --no-userinit \
  --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-binary")' \
  --eval '(harness-demos-binary:run-demos)'
```

See [captured output](demo-output.txt).
