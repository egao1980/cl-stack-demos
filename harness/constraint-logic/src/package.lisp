(defpackage #:harness-demos-constraint-logic
  (:use #:cl #:constraint-logic-protocol)
  (:local-nicknames (#:datalog #:constraint-logic-backend-datalog))
  (:export #:run-demos))
