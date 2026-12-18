(defpackage #:harness-demos-lisp-mcp-shared
  (:use #:cl)
  (:local-nicknames (#:mcp #:mcp-protocol)
                    (#:hp #:http-protocol))
  (:export #:run-demos))
