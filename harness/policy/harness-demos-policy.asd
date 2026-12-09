(defsystem "harness-demos-policy"
  :version "0.3.0"
  :description "Demo of policy-protocol 0.4.1 on logic-protocol 0.4.1 / logic-backend-datalog 0.4.1: a user / project / session agent-permission policy loaded from text (permit / forbid / ask, plan-mode conditions, :last-match and :forbid-overrides), a decision table, proof text and why-nots, SKIP-RULE and CONTINUE; one shared policy and one logic program read from 8 threads; (:exact ...) patterns, named defaults, numeric thresholds, canonical sexp loading, circular text refused with USE-VALUE; reserved relation names, batch ADD-RULES timing, EXPLAIN :DEPTH; action-scoped named defaults (:for-action) with their USE-VALUE error cases"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "policy-protocol" "0.4.1")
               (:version "logic-protocol" "0.4.1")
               (:version "logic-backend-datalog" "0.4.1")
               "bordeaux-threads")
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
