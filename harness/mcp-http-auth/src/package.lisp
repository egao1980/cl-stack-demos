(defpackage #:harness-demos-mcp-http-auth
  (:use #:cl)
  (:local-nicknames (#:mcp #:mcp-protocol)
                    (#:hp #:http-protocol)
                    (#:mbsh #:mcp-backend-streamable-http))
  (:export #:run-demos))
