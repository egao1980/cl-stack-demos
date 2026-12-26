(defsystem "harness-demos-optimize-facts"
  :version "0.3.0"
  :description "Demo of optimize-protocol/logic (optimize-protocol 0.10.0; logic-protocol/optimize before): an optimization problem stated as facts of a Datalog program, fact deltas re-solved through an optimize-protocol session, an infeasible core explained back to rules and application facts, integer and Boolean choices from facts, acceptance criteria that speak of pairs, LOGIC-OPTIMIZE-ERROR with its CONTINUE restart, measured times, and the region of the problem (optimize-protocol 0.6.0): ranges, an entailment whose evidence names the facts behind it, a projection"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "logic-protocol" "0.9.0")
               (:version "optimize-protocol/logic" "0.10.0")
               (:version "logic-backend-datalog" "0.8.1")
               (:version "optimize-protocol" "0.6.0")
               (:version "optimize-protocol/acceptance" "0.6.0")
               (:version "optimize-backend-simplex" "0.3.0")
               (:version "optimize-backend-cassowary" "0.1.0"))
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
