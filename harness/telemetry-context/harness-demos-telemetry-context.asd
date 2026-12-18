(asdf:defsystem "harness-demos-telemetry-context"
  :version "0.1.0"
  :description "Route request context to spans and Prometheus labels"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "telemetry-protocol" "0.5.0"))
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
