(defpackage #:harness-demos-sat-certificates
  (:use #:cl)
  (:local-nicknames (#:sat #:sat-protocol)
                    (#:conf #:sat-protocol/conformance)
                    (#:dpll #:sat-backend-dpll)
                    (#:cdcl #:sat-backend-cdcl))
  (:export #:run-demos))
