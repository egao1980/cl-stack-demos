(defsystem "harness-demos-redis"
  :version "0.1.0"
  :description "Demo of redis-protocol 0.1.0 and cache-backend-redis 0.4.0 against a scratch valkey-server / redis-server started for the run: a hash and a sorted set with scores, a stream with a consumer group (XADD, XREADGROUP, XPENDING, XACK), RUN-TRANSACTION retrying after a second connection changes the watched key, a background RUN-SUBSCRIBER printing PUBLISH messages for a channel and a pattern, and the same commands through a cache-backend-redis backend. Skips with a message when no server binary is found."
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "redis-protocol" "0.1.0")
               (:version "cache-backend-redis" "0.4.0")
               (:version "cache-protocol" "0.3.1")
               (:version "io-socket" "0.2.0")
               (:version "process-protocol" "0.4.2")
               (:version "process-backend-uiop" "0.3.5")
               "bordeaux-threads")
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
