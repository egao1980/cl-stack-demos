(defpackage #:harness-demos-mcp-http-stream
  (:use #:cl)
  (:local-nicknames (#:mcp #:mcp-protocol)
                    (#:hp #:http-protocol)
                    (#:cp #:concurrency-protocol)
                    (#:mbsh #:mcp-backend-streamable-http))
  (:export #:run-demos))
