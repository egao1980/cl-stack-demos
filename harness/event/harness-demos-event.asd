(asdf:defsystem "harness-demos-event"
  :version "0.1.0"
  :description "Run and await promises without setting up an event loop"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "event-protocol" "0.8.0")
               "event-protocol/promises"
               (:version "event-backend-libuv" "0.2.13"))
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
