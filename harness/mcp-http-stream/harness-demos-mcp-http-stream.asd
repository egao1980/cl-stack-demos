(defsystem "harness-demos-mcp-http-stream"
  :version "0.1.0"
  :description "Demo of mcp-backend-streamable-http 0.8.0 (#11): SSE read as it arrives (a server request answered while its POST stream is open), the GET stream (OPEN-SERVER-STREAM), legacy HTTP+SSE servers spoken, MCP-TRANSPORT-UNSUPPORTED with a restart"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "mcp-backend-streamable-http" "0.8.0")
               "mcp-protocol"
               "rpc-protocol"
               "sse-protocol"
               "concurrency-protocol"
               "http-protocol"
               "http-backend-async"
               "event-protocol"
               "event-backend-libuv"
               "http-server-protocol"
               "http-server-backend-async")
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
