(defsystem "harness-demos-confined-terminal"
  :version "0.1.0"
  :description "Demo of a pty opened before its child (pty-protocol 0.2.0) and of a sandboxed shell command that may use its own terminal and no other (agent-tools 0.8.1 on Seatbelt)"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "pty-protocol" "0.2.0")
               (:version "pty-backend-native" "0.3.0")
               (:version "compute-protocol" "0.7.0")
               (:version "compute-backend-seatbelt" "0.2.0")
               (:version "agent-tools" "0.8.1")
               "json-protocol"
               "encoding-protocol")
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
