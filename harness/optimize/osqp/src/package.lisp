(defpackage #:harness-demos-optimize-osqp
  (:use #:cl #:optimize-protocol)
  (:local-nicknames (#:osqp #:optimize-backend-osqp)
                    (#:qp #:optimize-backend-qp)
                    (#:simplex #:optimize-backend-simplex)
                    (#:highs #:optimize-backend-highs)
                    (#:acceptance #:optimize-protocol/acceptance))
  (:export #:run-demos))
