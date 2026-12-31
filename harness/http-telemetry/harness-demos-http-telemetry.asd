(defsystem "harness-demos-http-telemetry"
  :version "0.1.0"
  :description "Demo of http-protocol 0.14.0 and 0.15.0: a span tree and log lines for a retried request, a failed one with a restart, a request's cookies, and an origin that answers conditional and range requests with the exported parsers"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "http-protocol" "0.15.0")
               (:version "http-backend-async" "0.8.2")
               (:version "telemetry-protocol" "0.5.1")
               (:version "log-protocol" "0.3.0")
               "event-backend-libuv"
               "process-backend-uiop"
               "usocket" "bordeaux-threads" "babel")
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "origin")
               (:file "demo")))
