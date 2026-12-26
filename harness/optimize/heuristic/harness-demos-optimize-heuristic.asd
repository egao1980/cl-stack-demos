(defsystem "harness-demos-optimize-heuristic"
  :version "0.1.0"
  :description "Demo of heuristic optimization (optimize-protocol 0.7.1, optimize-backend-local-search 0.1.1): a black-box objective the exact backend refuses, an anytime run watched, stopped by acceptance criteria and resumed, a seed repeated, a heuristic answer judged against an exact bound, the three strategies on one landscape, the conditions and restarts of a run, and steps per second"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "optimize-protocol" "0.7.1")
               (:version "optimize-protocol/acceptance" "0.7.1")
               (:version "logic-backend-datalog" "0.8.1")
               (:version "optimize-backend-local-search" "0.1.1")
               (:version "optimize-backend-simplex" "0.3.0"))
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
