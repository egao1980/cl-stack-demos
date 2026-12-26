(defpackage #:harness-demos-http-server-cleartext
  (:use #:cl)
  (:local-nicknames (#:srv #:http-server-protocol)
                    (#:h2 #:http-server-backend-http2)
                    (#:tel #:telemetry-protocol))
  (:export #:run-demos))
