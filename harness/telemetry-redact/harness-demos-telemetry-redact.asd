(defsystem "harness-demos-telemetry-redact"
  :version "0.1.0"
  :description "Secrets inside strings and exception messages, before a span stores them (telemetry-protocol 0.7.0)"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "telemetry-protocol" "0.7.0"))
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
