(defsystem "harness-demos-logic-check-model"
  :version "0.1.0"
  :description "Demo of logic-protocol 0.5.0 CHECK-MODEL (egao1980/logic-protocol#13) on logic-backend-datalog 0.4.2: a stratified access policy over network reachability (recursion, negation, a >= built-in) checked closed and supported; EXPLAIN proofs and why-nots validated by CHECK-PROOF and CHECK-WHY-NOT; planted wrong models refused with MODEL-CHECK-FAILURE (extra fact, missing fact, cyclic proofs, false why-not reasons, wrong deltas); CHECKED around updates, a new rule and a budget USE-VALUE; CHECK-WEAK on weak constraints; checker cost on bigger graphs; the model cross-checked against clingo"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "logic-protocol" "0.5.0")
               "logic-protocol/conformance"
               (:version "logic-backend-datalog" "0.4.2"))
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
