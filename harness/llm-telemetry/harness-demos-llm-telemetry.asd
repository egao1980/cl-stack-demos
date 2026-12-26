(defsystem "harness-demos-llm-telemetry"
  :version "0.1.0"
  :description "Demo: spans, metrics and opt-in content of LLM calls"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "llm-protocol" "0.15.0")
               (:version "llm-protocol/telemetry" "0.5.0")
               (:version "telemetry-protocol" "0.6.0"))
  :pathname "src"
  :serial t
  :components ((:file "package")
               (:file "demo")))
