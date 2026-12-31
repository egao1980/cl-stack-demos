(defsystem "harness-demos-mcp-http-auth"
  :version "0.1.0"
  :description "Demo of mcp-backend-streamable-http 0.7.0 (#27, #26): bearer tokens to principals with :authenticate / bearer-authenticator, the principal in tool handlers, 401 before the body, sessions bound to their principal, mcp-serve on http-server-backend-async by default"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "mcp-backend-streamable-http" "0.11.1")
               "mcp-protocol"
               "rpc-protocol"
               "http-protocol"
               "http-backend-async"
               "event-protocol"
               "event-backend-libuv"
               "process-backend-uiop"
               "http-server-protocol"
               "crypto-backend-ironclad")
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
