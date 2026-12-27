# Stop reading a mail that is too large

`parse-mime` reads at most 64 MiB from a stream (mime-protocol 0.7.0).
The demo writes a mail of 70 MiB to a temporary file and parses it three times:

- with the default it signals `mime-limit-error`, before the end of the file
- with `:max-octets` 1 MiB it stops much earlier
- with `:max-octets` 80 MiB it reads the message

`:max-octets nil` is no limit. Octets and strings are in memory already, so
they are held to the limit only when you give it.

Run from this directory.

```sh
cl-repo run -- sbcl --non-interactive --no-userinit \
  --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-mime-message-limit")' \
  --eval '(harness-demos-mime-message-limit:run-demos)'
```

See [captured output](demo-output.txt).
