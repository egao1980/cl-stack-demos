(defpackage #:trust-rules
  (:use #:cl)
  (:documentation "Home of the generated function and its locals."))

(defpackage #:harness-demos-policy-to-lisp
  (:use #:cl)
  (:local-nicknames (#:policy #:policy-protocol)
                    (#:logic #:logic-protocol)
                    (#:datalog #:logic-backend-datalog))
  (:export #:run-demos #:*generated-file*))
