(defpackage #:harness-demos-http-server-media-type
  (:use #:cl)
  (:local-nicknames (#:srv #:http-server-protocol)
                    (#:hp #:http-protocol)
                    (#:rpc #:rpc-protocol)
                    (#:rpc-http #:rpc-backend-http)
                    (#:mcp #:mcp-protocol)
                    (#:mcp-http #:mcp-backend-streamable-http))
  (:export #:run-demos))
