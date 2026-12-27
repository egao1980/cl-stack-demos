(defpackage #:harness-demos-trace-propagation
  (:use #:cl)
  (:local-nicknames (#:tel #:telemetry-protocol)
                    (#:hp #:http-protocol)
                    (#:hs #:http-server-protocol)
                    (#:proc #:process-protocol))
  (:export #:run-demos))
