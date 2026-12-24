(defsystem "harness-demos-optimize"
  :version "0.1.0"
  :description "Demo of optimize-protocol 0.1.0 on optimize-backend-simplex 0.1.0: a production plan as data, exact optimum, duals, a certificate checked and damaged, an infeasible variant with its Farkas certificate and irreducible core, an unbounded variant with its ray, conditions and restarts (USE-BACKEND, STORE-VALUE), solve times on generated problems"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "optimize-protocol" "0.1.0")
               "optimize-protocol/conformance"
               (:version "optimize-backend-simplex" "0.1.0"))
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
