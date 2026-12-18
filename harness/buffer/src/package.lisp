(defpackage #:harness-demos-buffer
  (:use #:cl)
  (:import-from #:stack-buffer #:with-input-from-octets #:with-output-to-octets)
  (:export #:run-demos))
