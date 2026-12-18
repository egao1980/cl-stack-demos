(defsystem "harness-demos-atomic"
  :version "0.1.0"
  :description "Publish a payload with a ready flag and memory barriers"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "atomic-protocol" "0.2.0") "concurrency-protocol")
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
