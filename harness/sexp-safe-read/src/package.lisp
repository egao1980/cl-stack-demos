(defpackage #:harness-demos-sexp-safe-read
  (:use #:cl)
  (:import-from #:sexp-protocol
                #:safe-read-sexp #:sexp-unsafe-syntax #:sexp-unsafe-syntax-reason
                #:make-sexp-backend)
  (:local-nicknames (#:serdes #:serdes-protocol)
                    (#:policy #:policy-protocol)
                    (#:logic #:logic-protocol)
                    (#:datalog #:logic-backend-datalog))
  (:export #:run-demos
           ;; the DSL words of the settings file in section 1
           #:defpolicy #:permit #:forbid #:ask))
