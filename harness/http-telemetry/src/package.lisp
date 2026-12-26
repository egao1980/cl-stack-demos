(defpackage #:harness-demos-http-telemetry
  (:use #:cl)
  (:local-nicknames (#:hp #:http-protocol)
                    (#:tel #:telemetry-protocol)
                    (#:log #:log-protocol))
  (:export #:run-demos))
