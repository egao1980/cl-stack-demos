(defsystem "harness-demos-sat-proofs"
  :version "0.1.0"
  :description "Demo of sat-protocol 0.4.0 proof logging (egao1980/sat-protocol#11): :PROOF sinks on SOLVE, MINIMIZE, UNSAT-CORE and sessions, MAKE-PROOF-COLLECTOR and its records, DRAT write/read, DIMACS files, CHECK-UNSAT-PROOF and CHECK-MODEL from sat-protocol/conformance on pigeonhole proofs, damaged proofs refused at their failing line, assumptions, SAT-PROOF-UNSUPPORTED with CONTINUE on sat-backend-cdcl and sat-backend-dpll, and a Glucose proof from python-sat checked by the Lisp checker"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "sat-protocol" "0.4.0")
               "sat-protocol/conformance"
               (:version "sat-backend-cdcl" "0.2.0")
               (:version "sat-backend-dpll" "0.1.0"))
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
