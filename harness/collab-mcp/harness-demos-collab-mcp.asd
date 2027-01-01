(defsystem "harness-demos-collab-mcp"
  :version "0.6.0"
  :description "Demo of collab-mcp 0.5.0: the collab MCP tool over streamable HTTP with no token, on loopback plus a second address and an allowed .local name, the Host / Origin guard on; two machines sharing lanes (one record per item), reservations, a board and a work queue; tool errors that list the ops, restarts as arguments, the command line (serve --db --host --allow-host, call) and the delete ops on the SQLite store"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "collab-mcp" "0.7.0")
               "collab-mcp/tool"
               "collab-protocol"
               "mcp-protocol"
               "rpc-backend-inprocess"
               "http-protocol"
               "http-backend-async"
               "event-protocol"
               "event-backend-libuv"
               "concurrency-protocol"
               "process-protocol"
               "sysinfo-protocol")
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
