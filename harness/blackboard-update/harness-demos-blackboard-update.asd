(defsystem "harness-demos-blackboard-update"
  :version "0.1.0"
  :description "A board several writers share: atomic updates, a write gate, one-step merges"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "blackboard-protocol" "0.6.0") "concurrency-protocol")
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
