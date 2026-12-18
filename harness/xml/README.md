# Keep a doctype without fetching its DTD

To read an XML document with an external DTD, handle just the condition
that reports the refusal to fetch it.

```lisp
(handler-bind ((xml-protocol:xml-external-dtd-refused #'continue))
  (xml-protocol:decode "<!DOCTYPE score PUBLIC 'Example' 'score.dtd'><score/>"))
```

The demo checks that the root element and both identifiers survive.
It then reads a document with an unknown entity and checks that the
same handler lets that error through.

Run from this directory with `xml-protocol` and `xml-backend-native` 0.8.0 or later.

```sh
cl-repo run -- sbcl --non-interactive --no-userinit \
  --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-xml")' \
  --eval '(harness-demos-xml:run-demos)'
```

See [captured output](demo-output.txt).
