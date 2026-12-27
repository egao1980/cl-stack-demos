(defsystem "harness-demos-trace-propagation"
  :version "0.1.0"
  :description "One trace over two HTTP services and a child process: W3C traceparent, tracestate and baggage (telemetry-protocol 0.8.0)"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "telemetry-protocol" "0.8.0")
               (:version "http-server-protocol" "0.16.0")
               (:version "http-server-backend-async" "0.5.0")
               "http-protocol"
               "http-backend-async"
               "event-protocol"
               "event-backend-libuv"
               "process-protocol"
               "process-backend-uiop")
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
