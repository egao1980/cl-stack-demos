(defsystem "harness-demos-optimize-session-answer"
  :version "0.1.0"
  :description "Demo of session-solution (optimize-protocol 0.12.0): the acceptance criteria judge the answer a layout session shows, not that of a second solve; an infeasible session's certificate is checked"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "optimize-protocol" "0.12.0")
               (:version "optimize-protocol/acceptance" "0.12.0")
               (:version "logic-backend-datalog" "0.8.1")
               (:version "optimize-backend-simplex" "0.4.0")
               (:version "optimize-backend-cassowary" "0.1.0"))
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
