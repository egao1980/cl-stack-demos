(defsystem "harness-demos-collab-mcp"
  :version "0.2.0"
  :description "Demo of collab-mcp 0.3.0: the collab MCP tool over streamable HTTP with bearer tokens, two machines sharing lanes (one record per item), reservations, a board and a work queue; tool errors that list the ops, restarts as arguments, the token file and the command line (serve --db, call)"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "collab-mcp" "0.3.0")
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
