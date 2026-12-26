(defsystem "harness-demos-agent-guardrails"
  :description "Typed tools, permissions that explain themselves, content guardrails"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "ai-agent-protocol" "0.28.0")
               (:version "policy-protocol" "0.6.1")
               "json-protocol"
               "json-backend-jzon"
               "llm-protocol"
               "event-protocol"
               "event-backend-libuv")
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
