# 24-bit integers and variable-length quantities

`harness-demos-binary` uses `pack-integer`, `unpack-integer`, `encode-vlq` and `decode-vlq` of
`binary-protocol` 0.2.0, for fields that Python's `struct` format language has no code for.

- **A MIDI track.** Three tempo events are written and read back: the delta time is a variable-length
  quantity, the tempo a 24-bit integer.
- **Damaged quantities.** One is cut by the end of the file, one by the end of its chunk (`:end`), and a
  run of 1000 continuation bytes stops at the 4-byte limit. Each error names the offset.
- **PCM samples.** Signed 24-bit little-endian samples, as in a WAV file. A sample out of range is
  clipped through the `use-value` restart.

## Run

```sh
cd harness/binary
cl-repo run -- sbcl --non-interactive --no-userinit \
  --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-binary")' \
  --eval '(harness-demos-binary:run-demos)'
```

See [captured output](demo-output.txt).
