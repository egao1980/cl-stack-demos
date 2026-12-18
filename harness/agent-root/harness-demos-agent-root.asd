(defsystem "harness-demos-agent-root"
  :version "0.1.0"
  :description "Demo: file tools stay beneath their root; a symlink swapped in after the path check is refused (agent-tools 0.6.0, cl-stack-pathlib 0.16.0)"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "agent-tools" "0.6.0")
               (:version "cl-stack-pathlib" "0.16.0")
               "ai-agent-protocol"
               "uiop")
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "run")))
