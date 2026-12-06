(defpackage #:harness-demos-logic-check-model
  (:use #:cl)
  (:local-nicknames (#:logic #:logic-protocol)
                    (#:check #:logic-protocol/conformance)
                    (#:datalog #:logic-backend-datalog))
  (:export #:run-demos))
