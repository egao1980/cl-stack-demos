(defsystem "harness-demos-agent-root"
  :version "0.3.0"
  :description "Demo: file tools stay beneath their root; a symlink swapped in after the path check is refused (agent-tools 0.6.0, cl-stack-pathlib 0.16.0); a write's :check sees the resolved path (cl-stack-pathlib 0.18.0); an in-root link retargeted after the permission check is refused in an agent run (agent-tools 0.7.0, ai-agent-protocol 0.24.0)"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "agent-tools" "0.7.0")
               (:version "cl-stack-pathlib" "0.18.0")
               (:version "ai-agent-protocol" "0.29.0")
               "llm-protocol"
               "event-protocol"
               "event-backend-libuv"
               "json-protocol"
               "uiop")
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "run")
               (:file "relink")
               (:file "possible-ban")))
