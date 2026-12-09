(defpackage #:harness-demos-zip-interop
  (:use #:cl)
  (:local-nicknames (#:zip #:compression-protocol)
                    (#:json #:json-protocol)
                    (#:proc #:process-protocol))
  (:export #:run-demos))
