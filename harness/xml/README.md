# Write a doctype, and keep one without fetching its DTD

`make-xml-doctype` makes the DOCTYPE node of a document. The demo writes a MusicXML one and reads it
back. It then shows what the constructor refuses: markup in the name, a public id with no system id, and
a system id that holds both kinds of quotes.

```lisp
(xml-protocol:make-xml-doctype "score-partwise"
                               :public-id "-//Recordare//DTD MusicXML 4.0 Partwise//EN"
                               :system-id "http://www.musicxml.org/dtds/partwise.dtd")
```

To read an XML document with an external DTD, handle just the condition
that reports the refusal to fetch it.

```lisp
(handler-bind ((xml-protocol:xml-external-dtd-refused #'continue))
  (xml-protocol:decode "<!DOCTYPE score PUBLIC 'Example' 'score.dtd'><score/>"))
```

The demo checks that the root element and both identifiers survive.
It then reads a document with an unknown entity and checks that the
same handler lets that error through.

Run from this directory with `xml-protocol` and `xml-backend-native` 0.9.0 or later.

```sh
cl-repo run -- sbcl --non-interactive --no-userinit \
  --eval '(require "asdf")' \
  --eval '(asdf:load-system "harness-demos-xml")' \
  --eval '(harness-demos-xml:run-demos)'
```

See [captured output](demo-output.txt).
