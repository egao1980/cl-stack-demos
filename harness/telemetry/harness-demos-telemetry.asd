(defsystem "harness-demos-telemetry"
  :version "0.1.0"
  :description "Demo of telemetry-protocol 0.3.1 Prometheus text 0.0.4 and OpenMetrics 1.0 exposition (telemetry-protocol#5): a request-handler loop on the aggregating backend (counter by method/route/status, in-flight up-down counter, latency and body-size histograms with custom and default boundaries, a queue gauge), both formats to a string and a stream, name and label mapping, the prometheus_client number format, invalid-metric-value with use-value and continue, telemetry-error for an unknown format, a user collector and the SBCL GC collector after a forced GC, /metrics on a loopback Hunchentoot server scraped by http-backend-async while four threads record, and prometheus_client's own parsers and exposition as the cross-check"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "telemetry-protocol" "0.3.1")
               (:version "binary-protocol" "0.3.0")
               (:version "http-server-protocol" "0.1.0")
               "http-server-backend-hunchentoot"
               (:version "http-protocol" "0.5.0")
               (:version "http-backend-async" "0.2.38")
               (:version "event-backend-libuv" "0.2.5")
               (:version "process-protocol" "0.4.1")
               (:version "process-backend-uiop" "0.3.4")
               "encoding-protocol"
               "trivial-garbage"
               "bordeaux-threads")
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
