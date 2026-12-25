(defsystem "harness-demos-collab-mcp"
  :version "0.3.0"
  :description "Demo of collab-mcp 0.4.0: the collab MCP tool over streamable HTTP with no token, on loopback plus a second address and an allowed .local name, the Host / Origin guard on; two machines sharing lanes (one record per item), reservations, a board and a work queue; tool errors that list the ops, restarts as arguments and the command line (serve --db --host --allow-host, call)"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "collab-mcp" "0.4.0")
               "collab-protocol"
               "mcp-protocol"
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
