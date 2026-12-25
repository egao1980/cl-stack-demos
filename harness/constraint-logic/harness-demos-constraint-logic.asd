(defsystem "harness-demos-constraint-logic"
  :version "0.1.0"
  :description "Demo of constraint-logic-protocol 0.1.1 on constraint-logic-backend-datalog 0.1.0 (constraint Datalog, slice CL0): panels and slots of a dynamic UI as rules with linear constraints; a query answered by constraint sets with FACT-BOUNDS and FACT-SAMPLE; HOLDS-P, EXPLAIN (the proof as data) and WHY-NOT with an infeasible core; subsumption and FACT-COVERS-P; CHECK-TERMINATION and CONSTRAINT-LOGIC-UNBOUNDED-RECURSION with CONTINUE; the step budget and the size limit as CONSTRAINT-LOGIC-BUDGET-EXCEEDED with STORE-VALUE; CONSTRAINT-LOGIC-SYNTAX-ERROR, CONSTRAINT-LOGIC-UNSUPPORTED and CONSTRAINT-LOGIC-NO-BACKEND with USE-BACKEND"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "constraint-logic-protocol" "0.1.1")
               (:version "constraint-logic-backend-datalog" "0.1.0"))
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
