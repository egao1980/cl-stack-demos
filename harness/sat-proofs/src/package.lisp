(defpackage #:harness-demos-sat-proofs
  (:use #:cl)
  (:local-nicknames (#:sat #:sat-protocol)
                    (#:conf #:sat-protocol/conformance)
                    (#:cdcl #:sat-backend-cdcl)
                    (#:dpll #:sat-backend-dpll))
  (:export #:run-demos))
