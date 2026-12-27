(defpackage #:harness-demos-redaction
  (:use #:cl)
  (:local-nicknames (#:redaction #:redaction-protocol)
                    (#:telemetry #:telemetry-protocol)
                    (#:log #:log-protocol))
  (:export #:run-demos))
