(defsystem "harness-demos-middleware-ops"
  :version "0.2.0"
  :description "Demo of middleware-metrics 0.1.1 (METRICS-HANDLER, HEALTH-HANDLER; middleware-protocol#7) and middleware-rate-limit 0.1.1 (RATE-LIMIT-HANDLER; middleware-protocol#5) on two loopback Hunchentoot servers through http-server-protocol, driven by http-backend-async on libuv: /metrics in Prometheus text 0.0.4 and OpenMetrics 1.0 by Accept, route labels from :ROUTE, mapped 500s and 429s counted, /healthz and /readyz flipping 200 to 503 with HEALTH-CHECK-FAILED seen by HANDLER-BIND; token buckets: a full burst at one instant (middleware-rate-limit#2 fixed), a burst then 429 with Retry-After and RateLimit-* headers, refill on the real clock, two keys, a policy layer with a stricter route limit and a banned key, EXPLAIN-RATE-LIMIT, RATE-LIMITED seen by HANDLER-BIND, RATE-LIMIT-STATE-ERROR with CONTINUE, 8 client threads against one bucket; prometheus_client's parsers on the scrape as the cross-check"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "middleware-metrics" "0.1.1")
               (:version "middleware-rate-limit" "0.1.1")
               (:version "middleware-protocol" "0.4.0")
               (:version "middleware-backend-clack" "0.2.0")
               (:version "telemetry-protocol" "0.3.2")
               (:version "policy-protocol" "0.4.1")
               (:version "cache-protocol" "0.2.0")
               (:version "http-server-protocol" "0.4.0")
               (:version "http-server-backend-hunchentoot" "0.3.0")
               (:version "http-protocol" "0.5.0")
               (:version "http-backend-async" "0.4.0")
               (:version "event-backend-libuv" "0.2.7")
               (:version "process-protocol" "0.4.2")
               (:version "process-backend-uiop" "0.3.5")
               "bordeaux-threads")
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
