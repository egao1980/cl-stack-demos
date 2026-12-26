(defsystem "harness-demos-constraint-logic"
  :version "0.4.0"
  :description "Demo of constraint-logic-protocol 0.4.0 on constraint-logic-backend-datalog 0.4.0 (constraint Datalog, slices CL0 to CL3): panels and slots of a dynamic UI as rules with linear constraints; a query answered by constraint sets with FACT-BOUNDS and FACT-SAMPLE; HOLDS-P, EXPLAIN (the proof as data) and WHY-NOT with an infeasible core; subsumption and FACT-COVERS-P; CHECK-TERMINATION and CONSTRAINT-LOGIC-UNBOUNDED-RECURSION with CONTINUE; the step budget and the size limit as CONSTRAINT-LOGIC-BUDGET-EXCEEDED with STORE-VALUE; CONSTRAINT-LOGIC-SYNTAX-ERROR, CONSTRAINT-LOGIC-UNSUPPORTED and CONSTRAINT-LOGIC-NO-BACKEND with USE-BACKEND; UPDATE as one write with its delta, DELTA-FORM as data that a second program replays, APPLY-DELTA, incremental against from nothing in counts, a budgeted write and a refused one; integer and Boolean variables: a schedule with start slots and a choice of machine, the SAT bridge as the zero-one backend, a why-not over the integers, FACT-OPTIMUM proven and stopped early with the verdict of acceptance criteria, and the refusal :INTEGER-ELIMINATION; QUERY-OPTIMA and QUERY-BEST, soft constraints by strength, and what is proven of a relation"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "constraint-logic-protocol" "0.4.0")
               (:version "constraint-logic-backend-datalog" "0.4.0")
               (:version "optimize-protocol" "0.8.0")
               "optimize-protocol/acceptance"
               ;; The bridge to sat-protocol, a store's zero-one backend.
               "optimize-protocol/sat"
               ;; Its COUNTING-STORE counts the questions put to the store.
               "constraint-logic-protocol/conformance")
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
