(defsystem "harness-demos-a2a-retry"
  :version "0.1.0"
  :description "Demo of a2a-protocol 0.6.0 restarts: RETRY around a transport backend but not the in-memory agent, WITH-AUTO-RETRY bounded by a retry policy (attempts, delay, retryable predicate), and a handler's error kept on the failed task in blocking, streaming and background mode"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "a2a-protocol" "0.6.0"))
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
