(defpackage #:harness-demos-constraint-logic
  (:use #:cl #:constraint-logic-protocol)
  (:local-nicknames (#:datalog #:constraint-logic-backend-datalog)
                    (#:conformance #:constraint-logic-protocol/conformance)
                    (#:optimize #:optimize-protocol)
                    (#:acceptance #:optimize-protocol/acceptance)
                    (#:bridge #:optimize-protocol/sat)
                    (#:simplex #:optimize-backend-simplex))
  (:export #:run-demos))
