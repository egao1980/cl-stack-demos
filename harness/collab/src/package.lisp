(defpackage #:harness-demos-collab
  (:use #:cl)
  (:local-nicknames (#:c #:collab-protocol)
                    (#:conc #:concurrency-protocol))
  (:export #:run-demos))
