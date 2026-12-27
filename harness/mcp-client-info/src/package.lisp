(defpackage #:harness-demos-mcp-client-info
  (:use #:cl)
  (:local-nicknames (#:mcp #:mcp-protocol)
                    (#:stdio #:rpc-backend-stdio)
                    (#:mcp-stdio #:mcp-backend-stdio)
                    (#:tel #:telemetry-protocol))
  (:export #:run-demos))
