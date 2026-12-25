(defpackage #:harness-demos-middleware-static
  (:use #:cl)
  (:local-nicknames (#:static #:middleware-static)
                    (#:mwc #:middleware-backend-clack)
                    (#:pl #:cl-stack-pathlib)
                    (#:srv #:http-server-protocol))
  (:export #:run-demos))
