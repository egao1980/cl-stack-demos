(defpackage #:harness-demos-serdes-events
  (:use #:cl)
  (:local-nicknames (#:serdes #:serdes-protocol)
                    (#:y #:yaml-protocol)
                    (#:json #:json-protocol))
  (:export #:run-demos))
