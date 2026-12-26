(defsystem "harness-demos-executors-blocking"
  :version "0.1.0"
  :description "Demo of blocking sections in cl-stack-executors: nested work deeper than the pool, the stats, the cap"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "cl-stack-executors" "0.3.0")
               (:version "concurrency-protocol" "0.4.1"))
  :pathname "src"
  :components ((:file "demo")))
