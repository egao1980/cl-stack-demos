(defpackage #:harness-demos-routes
  (:use #:cl)
  (:local-nicknames (#:srv #:http-server-protocol)
                    (#:hp #:http-protocol)
                    (#:enc #:encoding-protocol))
  (:export #:run-demos))
