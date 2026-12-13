(defpackage #:harness-demos-rpc-stdio-serve
  (:use #:cl)
  (:local-nicknames (#:rpc #:rpc-protocol)
                    (#:stdio #:rpc-backend-stdio))
  (:export #:run-demos))
