(defpackage #:harness-demos-htmx-context
  (:use #:cl)
  (:local-nicknames (#:rh #:rpc-backend-htmx)
                    (#:rhc #:rpc-backend-htmx/canvas)
                    (#:canvas #:canvas-protocol)
                    (#:rpc #:rpc-protocol))
  (:export #:run-demos #:no-app-context))
