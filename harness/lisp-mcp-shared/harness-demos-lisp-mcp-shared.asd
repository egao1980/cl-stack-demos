(defsystem "harness-demos-lisp-mcp-shared"
  :version "0.2.0"
  :description "Demo of lisp-mcp 0.23.0 (lisp-mcp#118, #127): one HTTP server for every session, /code /image /mcp endpoints, two sessions with the same image name, a reconnect that adopts its image, the Host / Origin / token / root guard, edits kept in the session root, several server roots"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "lisp-mcp" "0.23.0")
               "lisp-mcp/http"
               "repl-backend-shell"
               "mcp-protocol"
               "mcp-backend-streamable-http"
               "http-protocol"
               "http-backend-async"
               "event-protocol"
               "event-backend-libuv"
               "http-server-protocol"
               "usocket")
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
