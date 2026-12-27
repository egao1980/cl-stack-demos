(defsystem "harness-demos-mcp-stdio-concurrent"
  :version "0.1.0"
  :description "Demo of mcp-backend-stdio 0.4.0: an MCP server over stdio pipes answers a fast tools/call while a slow one runs (:dispatch :concurrent), the 0.3 one-at-a-time loop for contrast, a client timeout whose notifications/cancelled reaches the running tool, initialize as a barrier, progress from handler threads, a stack-exhausting tool answered -32603 (USE-VALUE restart on the client) and :bindings"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "mcp-backend-stdio" "0.6.0")
               (:version "rpc-backend-stdio" "0.6.1")
               (:version "mcp-protocol" "0.12.0")
               (:version "io-socket" "0.18.0")
               "rpc-protocol"
               "bordeaux-threads")
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
