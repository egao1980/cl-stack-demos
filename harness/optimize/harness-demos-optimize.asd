(defsystem "harness-demos-optimize"
  :version "0.3.0"
  :description "Demo of optimize-protocol 0.3.0 on optimize-backend-simplex 0.1.1, optimize-backend-cassowary 0.1.0 and optimize-backend-qp 0.1.0: a production plan as data, exact optimum, duals, a certificate checked and damaged, an infeasible variant with its Farkas certificate and irreducible core, an unbounded variant with its ray, conditions and restarts (USE-BACKEND, STORE-VALUE), solve times; strengths and :lex objectives on both backends, a layout session (a row of panels, window sizes, a dragged divider, an impossible width and its core, panels added and removed), session conditions, and measured times per pointer move; quadratic objectives with KKT certificates, squared against absolute levels, the layout with squared wishes, OPTIMIZE-NON-CONVEX with USE-VALUE, and times of the exact QP backend"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "optimize-protocol" "0.3.0")
               "optimize-protocol/conformance"
               (:version "optimize-backend-simplex" "0.1.0")
               (:version "optimize-backend-cassowary" "0.1.0")
               (:version "optimize-backend-qp" "0.1.0"))
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")
               (:file "layout")
               (:file "quadratic")))
