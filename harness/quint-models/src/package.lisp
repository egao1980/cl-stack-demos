(defpackage #:harness-demos-quint-models/maps
  (:use #:cl #:spec-protocol)
  (:shadow #:step) ; an action of both models
  (:export #:visits #:visits-seen #:visits-by-key #:visits-by-key-seen #:growth))

(defpackage #:harness-demos-quint-models
  (:use #:cl)
  (:local-nicknames (#:sat #:sat-protocol)
                    (#:conf #:sat-protocol/conformance)
                    (#:cdcl #:sat-backend-cdcl)
                    (#:cdcl-spec #:sat-backend-cdcl/spec)
                    (#:cdcl-model #:sat-backend-cdcl/model)
                    (#:dpll #:sat-backend-dpll)
                    (#:spec #:spec-protocol)
                    (#:itf #:spec-protocol.itf)
                    (#:mbt #:spec-protocol.mbt)
                    (#:quint #:spec-backend-quint)
                    (#:logic #:logic-protocol)
                    (#:datalog #:logic-backend-datalog)
                    (#:dred #:logic-backend-datalog/spec)
                    (#:dred-replay #:logic-backend-datalog/replay)
                    (#:maps #:harness-demos-quint-models/maps))
  (:export #:run-demos))
