# Write and read a packet in memory

`with-output-to-octets` collects the bytes written to a binary stream.
Here the first byte gives the payload length. The next three are the
payload, including a zero and two bytes with the high bit set.

`with-input-from-octets` opens the resulting vector for reading.
The example reads the length, copies the payload into a fresh vector
and checks for EOF immediately after the last byte.

Run from this directory with `buffer-protocol` 0.4.0 or later.

```sh
cl-repo run -- sbcl --non-interactive --no-userinit \
  --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-buffer")' \
  --eval '(harness-demos-buffer:run-demos)'
```

See [captured output](demo-output.txt).
