(defpackage #:harness-demos-telemetry
  (:use #:cl)
  (:local-nicknames (#:tel #:telemetry-protocol)
                    (#:srv #:http-server-protocol)
                    (#:hp #:http-protocol)
                    (#:proc #:process-protocol))
  (:export #:run-demos))
