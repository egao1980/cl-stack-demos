(defpackage #:harness-demos-optimize
  (:use #:cl #:optimize-protocol)
  (:local-nicknames (#:conf #:optimize-protocol/conformance)
                    (#:simplex #:optimize-backend-simplex))
  (:export #:run-demos))
