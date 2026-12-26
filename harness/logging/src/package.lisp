(defpackage #:harness-demos-logging/payments
  (:use #:cl)
  (:export #:charge #:report))

(defpackage #:harness-demos-logging
  (:use #:cl)
  (:local-nicknames (#:payments #:harness-demos-logging/payments))
  (:export #:run-demos))
