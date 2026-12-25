(defsystem "harness-demos-constraint-logic"
  :version "0.2.0"
  :description "Demo of constraint-logic-protocol 0.2.0 on constraint-logic-backend-datalog 0.2.0 (constraint Datalog, slices CL0 and CL1): panels and slots of a dynamic UI as rules with linear constraints; a query answered by constraint sets with FACT-BOUNDS and FACT-SAMPLE; HOLDS-P, EXPLAIN (the proof as data) and WHY-NOT with an infeasible core; subsumption and FACT-COVERS-P; CHECK-TERMINATION and CONSTRAINT-LOGIC-UNBOUNDED-RECURSION with CONTINUE; the step budget and the size limit as CONSTRAINT-LOGIC-BUDGET-EXCEEDED with STORE-VALUE; CONSTRAINT-LOGIC-SYNTAX-ERROR, CONSTRAINT-LOGIC-UNSUPPORTED and CONSTRAINT-LOGIC-NO-BACKEND with USE-BACKEND; UPDATE as one write with its delta, DELTA-FORM as data that a second program replays, APPLY-DELTA, incremental against from nothing in counts, a budgeted write and a refused one"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "constraint-logic-protocol" "0.2.0")
               (:version "constraint-logic-backend-datalog" "0.2.0")
               ;; Its COUNTING-STORE counts the questions put to the store.
               "constraint-logic-protocol/conformance")
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
