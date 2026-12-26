(defpackage #:harness-demos-http-cancel-h2c
  (:use #:cl)
  (:local-nicknames (#:hp #:http-protocol)
                    (#:hba #:http-backend-async)
                    (#:ev #:event-protocol)
                    (#:srv #:http-server-protocol)
                    (#:h2 #:http-server-backend-http2)
                    (#:threads #:stack-concurrency))
  (:export #:run-demos))
