(defsystem "harness-demos-cache-metrics"
  :version "0.2.0"
  :description "Demo of cache-protocol/telemetry (cache-protocol 0.5.0): hits, misses, evictions, expirations, entries and weight of two caches on a Prometheus page, without a key or a value of them; a Redis cache (cache-backend-redis 0.6.0) on the same page"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "cache-protocol" "0.5.0")
               (:version "cache-protocol/telemetry" "0.5.0")
               (:version "cache-backend-redis" "0.6.0")
               (:version "telemetry-protocol" "0.8.0"))
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
