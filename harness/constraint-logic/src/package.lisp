(defpackage #:harness-demos-constraint-logic
  (:use #:cl #:constraint-logic-protocol)
  (:local-nicknames (#:datalog #:constraint-logic-backend-datalog)
                    (#:conformance #:constraint-logic-protocol/conformance))
  (:export #:run-demos))
