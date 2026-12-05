(defpackage #:harness-demos-middleware
  (:use #:cl)
  (:local-nicknames (#:mw #:middleware-protocol)
                    (#:mwc #:middleware-protocol/clack)
                    (#:srv #:http-server-protocol)
                    (#:hp #:http-protocol)
                    (#:proc #:process-protocol))
  (:export #:run-demos))
