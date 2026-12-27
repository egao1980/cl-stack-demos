# Write and read a packet in memory, preview a large file

`with-output-to-octets` collects the bytes written to a binary stream.
Here the first byte gives the payload length. The next three are the
payload, including a zero and two bytes with the high bit set.

`with-input-from-octets` opens the resulting vector for reading.
The example reads the length, copies the payload into a fresh vector
and checks for EOF immediately after the last byte.

`read-stream-octets` with `:max 4096 :on-max :truncate` reads the start of
a 200,000-byte file. It says that the content was cut and takes only one
byte more than asked for. With the default `:on-max :error` the same limit
signals `buffer-limit-exceeded`, for a caller that needs all of it or nothing.

The demo depends on `buffer-protocol/octets`, the part of buffer-protocol that
does not load CFFI. The last line of the output checks that.

Run from this directory with `buffer-protocol` 0.7.0 or later.

```sh
cl-repo run -- sbcl --non-interactive --no-userinit \
  --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-buffer")' \
  --eval '(harness-demos-buffer:run-demos)'
```

See [captured output](demo-output.txt).
