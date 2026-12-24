(defpackage #:harness-demos-optimize-highs
  (:use #:cl #:optimize-protocol)
  (:local-nicknames (#:simplex #:optimize-backend-simplex)
                    (#:highs #:optimize-backend-highs))
  (:export #:run-demos))
