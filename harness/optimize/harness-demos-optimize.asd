(defsystem "harness-demos-optimize"
  :version "0.7.0"
  :description "Demo of optimize-protocol 0.6.0 on optimize-backend-simplex 0.3.0, optimize-backend-cassowary 0.1.0 and optimize-backend-qp 0.1.0: a production plan as data, exact optimum, duals, a certificate checked and damaged, an infeasible variant with its Farkas certificate and irreducible core, an unbounded variant with its ray, conditions and restarts (USE-BACKEND, STORE-VALUE), solve times; strengths and :lex objectives on both backends, a layout session (a row of panels, window sizes, a dragged divider, an impossible width and its core, panels added and removed), session conditions, and measured times per pointer move; quadratic objectives with KKT certificates, squared against absolute levels, the layout with squared wishes, OPTIMIZE-NON-CONVEX with USE-VALUE, and times of the exact QP backend; integer and Boolean variables by branch and bound, a budgeted run that answers :FEASIBLE with a bound and a gap and is judged for its purpose by acceptance criteria, 0-1 problems through the bridge to sat-protocol and back, coarseness relative to an estimate, OPTIMIZE-NOT-ZERO-ONE with USE-BACKEND, and times of branch and bound next to the bridge; the region of a problem: IMPLIED-BOUNDS, ENTAILS-P with evidence that CHECK-ENTAILMENT reads, PROJECT to one canonical form, why a row of a projection holds, a float backend refused, a budget on a projection, and times"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "optimize-protocol" "0.9.0")
               "optimize-protocol/conformance"
               "optimize-protocol/acceptance"
               "optimize-protocol/sat"
               (:version "logic-backend-datalog" "0.8.1")
               (:version "sat-protocol" "0.6.1")
               (:version "sat-backend-cdcl" "0.5.0")
               (:version "optimize-backend-simplex" "0.4.0")
               (:version "optimize-backend-cassowary" "0.1.0")
               (:version "optimize-backend-qp" "0.1.0"))
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")
               (:file "layout")
               (:file "quadratic")
               (:file "integer")
               (:file "region")
               (:file "short-form")))
