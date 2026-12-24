(defpackage #:harness-demos-command
  (:use #:cl #:command-protocol)
  (:import-from #:policy-protocol #:defpolicy)
  (:export #:run-demos))
