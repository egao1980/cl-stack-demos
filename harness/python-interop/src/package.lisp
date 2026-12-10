(defpackage #:harness-demos-python-interop
  (:use #:cl)
  (:local-nicknames (#:py #:python-backend-cffi)
                    (#:pa #:python-backend-cffi/async)
                    (#:sb #:stack-buffer)
                    (#:ev #:event-protocol)
                    (#:evp #:event-protocol/promises))
  (:export #:run-demos))
