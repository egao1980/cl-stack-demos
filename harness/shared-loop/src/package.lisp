(defpackage #:harness-demos-shared-loop
  (:use #:cl)
  (:local-nicknames (#:hp #:http-protocol)
                    (#:hba #:http-backend-async)
                    (#:ev #:event-protocol)
                    (#:srv #:http-server-protocol))
  (:export #:run-demos))
