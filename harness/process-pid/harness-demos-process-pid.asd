(defsystem "harness-demos-process-pid"
  :version "0.1.0"
  :description "Stop a server by its pid file: process-protocol signal-pid / pid-alive-p, and run / launch refusing unknown keywords"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "process-protocol" "0.18.0")
               (:version "process-backend-uiop" "0.8.0"))
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
