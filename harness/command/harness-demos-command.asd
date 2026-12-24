(defsystem "harness-demos-command"
  :version "0.1.0"
  :description "Demo of command-protocol 0.1.0: an item list's commands declared once, enabled and disabled by a policy-protocol rule with the policy's explanation, command lines parsed and unparsed, a pending invocation filled argument by argument, run-command with its conditions and restarts, and a command added and removed at run time"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "command-protocol" "0.1.0")
               (:version "policy-protocol" "0.6.1")
               (:version "logic-backend-datalog" "0.8.1"))
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
