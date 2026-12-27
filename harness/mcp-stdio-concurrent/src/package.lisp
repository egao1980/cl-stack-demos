(defpackage #:harness-demos-mcp-stdio-concurrent
  (:use #:cl)
  (:local-nicknames (#:mcp #:mcp-protocol)
                    (#:rpc #:rpc-protocol)
                    (#:stdio #:rpc-backend-stdio)
                    (#:mcp-stdio #:mcp-backend-stdio)
                    (#:ios #:io-socket))
  (:export #:run-demos))
