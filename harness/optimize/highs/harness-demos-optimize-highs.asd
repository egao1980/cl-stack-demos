(defsystem "harness-demos-optimize-highs"
  :version "0.2.0"
  :description "Demo of optimize-backend-highs 0.1.0 on cl-stack-highs 1.16.1.0: the production plan of the optimize tour and its infeasible variant on the native HiGHS solver, certificates checked exactly in Lisp, solve times against the exact simplex, a 15000-variable problem on both, an answer whose reconstruction is not exact, the step budget, the missing native library with its restart, costs of 10^30, and the acceptance criteria of optimize-protocol 0.4.0 judging the answer that is not proved"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "optimize-protocol" "0.4.0")
               (:version "optimize-protocol/acceptance" "0.4.0")
               (:version "logic-backend-datalog" "0.8.1")
               (:version "optimize-backend-simplex" "0.1.1")
               (:version "optimize-backend-highs" "0.1.0")
               (:version "cl-stack-highs" "1.16.1.0")
               "asdf-native"
               "process-backend-uiop")
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")
               ;; Each is loaded by a child Lisp (sections 4 and 7), not by this system.
               (:static-file "simplex-budget-child.lisp")
               (:static-file "missing-library-child.lisp")))
