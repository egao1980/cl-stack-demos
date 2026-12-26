(defpackage #:harness-demos-task-groups
  (:use #:cl)
  (:local-nicknames (#:ev #:event-protocol)
                    (#:evp #:event-protocol/promises)
                    (#:bb #:blackbird)
                    (#:ios #:io-socket)
                    (#:hp #:http-protocol)
                    (#:hba #:http-backend-async))
  (:export #:run-demos))
