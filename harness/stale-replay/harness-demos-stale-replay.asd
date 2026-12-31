(defsystem "harness-demos-stale-replay"
  :version "0.1.0"
  :description "Demo of http-backend-async 0.8.0's opt-in replay of a non-idempotent request on a stale pooled connection (http-backend-async#77): a loopback origin closes each kept-alive connection after one answer; a GET is replayed by default, a POST only with :retry-stale-non-idempotent or *retry-stale-non-idempotent*"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "http-protocol" "0.10.2")
               (:version "http-backend-async" "0.8.0")
               "event-backend-libuv"
               "process-backend-uiop"
               "usocket" "bordeaux-threads" "babel")
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
