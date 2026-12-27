(defpackage #:harness-demos-buffer
  (:use #:cl)
  (:import-from #:stack-buffer #:buffer-limit-exceeded #:read-stream-octets
                #:with-input-from-octets #:with-output-to-octets)
  (:export #:run-demos))
