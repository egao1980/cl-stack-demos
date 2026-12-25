(defpackage #:harness-demos-schema-dump
  (:use #:cl)
  (:local-nicknames (#:schema #:schema-protocol)
                    (#:json #:json-protocol))
  (:export #:run-demos))
