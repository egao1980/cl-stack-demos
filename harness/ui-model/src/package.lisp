(defpackage #:harness-demos-ui-model
  (:use #:cl)
  (:local-nicknames (#:spec #:spec-protocol)
                    (#:itf #:spec-protocol.itf)
                    (#:mbt #:spec-protocol.mbt)
                    (#:um #:ui-spec)
                    (#:umh #:ui-spec.headless)
                    (#:quint #:spec-backend-quint))
  (:export #:run-demos))
