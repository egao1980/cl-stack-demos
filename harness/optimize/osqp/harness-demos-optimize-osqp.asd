(defsystem "harness-demos-optimize-osqp"
  :version "0.1.0"
  :description "Demo of optimize-backend-osqp 0.1.0 on cl-stack-osqp 1.0.0.0: a convex quadratic problem on the native OSQP solver with its stated accuracy and statistics, the acceptance criteria of optimize-protocol 0.4.0 judging the answer, least-squares layouts timed against the exact QP backend, linear problems against HiGHS and the exact simplex, and the failure paths: infeasible, unbounded, and OSQP-NOT-CONVERGED with its restarts"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "optimize-protocol" "0.4.0")
               (:version "optimize-protocol/acceptance" "0.4.0")
               (:version "logic-backend-datalog" "0.8.1")
               (:version "optimize-backend-osqp" "0.1.0")
               (:version "cl-stack-osqp" "1.0.0.0")
               (:version "optimize-backend-qp" "0.1.0")
               (:version "optimize-backend-simplex" "0.1.1")
               (:version "optimize-backend-highs" "0.1.0")
               (:version "cl-stack-highs" "1.16.1.0"))
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
