(defsystem "harness-demos-sat-certificates"
  :version "0.1.0"
  :description "Demo of sat-protocol 0.5.0 certificates on the real solvers sat-backend-cdcl 0.3.0 and sat-backend-dpll 0.2.0 (DRAT proofs): MINIMIZE :CERTIFICATE T for every strategy and for :LEX, UNSAT-CORE :CERTIFICATE T, CHECK-OPTIMUM-CERTIFICATE and CHECK-CORE-CERTIFICATE from sat-protocol/conformance, damaged certificates and proofs refused, SAT-PROOF-UNSUPPORTED with CONTINUE, solver proofs checked by CHECK-UNSAT-PROOF and drat-trim, solve time with and without a proof sink, optima cross-checked against python-sat RC2"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "sat-protocol" "0.5.0")
               "sat-protocol/conformance"
               (:version "sat-backend-dpll" "0.2.0")
               (:version "sat-backend-cdcl" "0.3.0")
               (:version "process-protocol" "0.4.2")
               (:version "process-backend-uiop" "0.3.5"))
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
