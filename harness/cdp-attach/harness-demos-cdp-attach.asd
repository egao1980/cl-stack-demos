(defsystem "harness-demos-cdp-attach"
  :version "0.1.0"
  :description "Demo of repl-backend-cdp 0.3.1: attach to a running Node or browser by its port"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "repl-backend-cdp" "0.3.1")
               (:version "http-backend-async" "0.10.0")
               "event-backend-libuv"
               "process-protocol"
               "process-backend-uiop")
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
