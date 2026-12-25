(defpackage #:harness-demos-collab-mcp
  (:use #:cl)
  (:local-nicknames (#:mcp #:mcp-protocol)
                    (#:hp #:http-protocol)
                    (#:cm #:collab-mcp))
  (:export #:run-demos))
