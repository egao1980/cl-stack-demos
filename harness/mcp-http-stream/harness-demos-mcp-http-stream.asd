(defsystem "harness-demos-mcp-http-stream"
  :version "0.1.0"
  :description "Demo of mcp-backend-streamable-http 0.9.0. Client (0.8.0, #11): SSE read as it arrives, the GET stream, legacy HTTP+SSE servers, MCP-TRANSPORT-UNSUPPORTED with a restart. Server (0.9.0): progress sent while a tool runs (#38), :PRINCIPAL-TEST (#32), sessions that end with their client (#37), tool parameters in Mcp-Param-* headers (#41)"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "mcp-backend-streamable-http" "0.12.0")
               "encoding-protocol"
               "io-socket"
               (:version "mcp-protocol" "0.13.1")
               "rpc-protocol"
               "sse-protocol"
               "concurrency-protocol"
               "http-protocol"
               "http-backend-async"
               "event-protocol"
               "event-backend-libuv"
               "process-backend-uiop"
               (:version "http-server-protocol" "0.15.0")
               "http-server-backend-async")
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
