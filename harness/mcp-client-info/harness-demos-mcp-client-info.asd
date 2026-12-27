(defsystem "harness-demos-mcp-client-info"
  :version "0.1.0"
  :description "Demo of mcp-protocol 0.13.1: a tool that knows its client's name and capabilities, a question that reaches 2025-11-25 and 2026-07-28 clients, log messages only at the level asked for, one trace through client and server, and a question nobody answers (PROVIDE-INPUT restart)"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "mcp-backend-stdio" "0.7.0")
               (:version "mcp-protocol" "0.13.1")
               (:version "telemetry-protocol" "0.9.0")
               "rpc-backend-stdio"
               "bordeaux-threads")
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
