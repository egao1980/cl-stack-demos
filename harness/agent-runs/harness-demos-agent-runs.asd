(defsystem "harness-demos-agent-runs"
  :description "What an agent run reports: log lines and event kinds"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "ai-agent-protocol" "0.27.0")
               (:version "log-protocol" "0.2.0")
               "llm-protocol"
               "event-protocol"
               "event-backend-libuv")
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
