(defsystem "harness-demos-redaction"
  :version "0.2.0"
  :description "Secrets out of texts, URLs, spans and log lines (redaction-protocol 0.1.0)"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "redaction-protocol" "0.1.0")
               (:version "telemetry-protocol" "0.9.0")
               (:version "log-protocol" "0.4.0"))
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
