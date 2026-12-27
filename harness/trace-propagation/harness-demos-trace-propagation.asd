(defsystem "harness-demos-trace-propagation"
  :version "0.2.0"
  :description "One trace over two HTTP services and a child process: W3C traceparent, tracestate and baggage, by hand and by the HTTP client and server"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "telemetry-protocol" "0.9.0")
               (:version "http-server-protocol" "0.17.0")
               (:version "http-server-backend-async" "0.6.0")
               (:version "http-protocol" "0.16.0")
               (:version "http-backend-async" "0.10.0")
               "event-protocol"
               "event-backend-libuv"
               "process-protocol"
               "process-backend-uiop")
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
