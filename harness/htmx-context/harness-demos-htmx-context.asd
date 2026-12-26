(defsystem "harness-demos-htmx-context"
  :version "0.1.0"
  :description "rpc-backend-htmx 0.8.0 per-app context (#35): two apps over one transport and one handler table, each with its own :context, read by (htmx-context) in a :call-response, a :notify, a :call-stream writer after the app returned and over JSON-RPC (jsonrpc-handler :context); an app with no context signals no-app-context, answered 500 or recovered by use-value"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "rpc-backend-htmx" "0.10.0")
               (:version "rpc-backend-htmx/canvas" "0.10.0")
               (:version "canvas-protocol" "0.16.0")
               (:version "rpc-protocol" "0.2.0")
               (:version "middleware-cross-origin" "0.1.0")
               (:version "session-protocol/middleware" "0.3.0"))
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
