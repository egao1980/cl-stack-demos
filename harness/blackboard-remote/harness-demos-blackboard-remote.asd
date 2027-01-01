(defsystem "harness-demos-blackboard-remote"
  :version "0.1.0"
  :description "Two processes share one blackboard: section tools behind a gate, and a remote board"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "blackboard-wire" "0.2.0")
               (:version "blackboard-wire/mcp" "0.2.0")
               (:version "blackboard-protocol" "0.7.0")
               (:version "mcp-protocol" "0.13.1")
               (:version "mcp-backend-stdio" "0.7.0")
               "process-backend-uiop"
               (:feature :sbcl "sb-posix"))
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "owner")
               (:file "member")))
