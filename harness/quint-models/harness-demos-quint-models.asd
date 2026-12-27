(defsystem "harness-demos-quint-models"
  :version "0.3.0"
  :description "Demo of the verification epic batch 3 (egao1980/cl-stack#615): sat-backend-cdcl 0.4.0 :TRACE-HOOK event streams (PHP(3,2), a SAT instance, restarts and reductions) with counts against the statistics and unchanged answers, traced runs checked event by event against the CDCL model and corrupted streams refused, the six frozen CDCL runs replayed on the model and re-run on the solver; sat-protocol 0.6.0 session traces replayed on CDCL, DPLL and the reference backends, a damaged trace diverging (CONTINUE, ABORT-TRACE); logic-backend-datalog 0.4.3 DRed updates (two derivations, a cycle, a negation stratum) against from-scratch models, the frozen DRed traces and the broken no-re-derive trace; fresh quint run --mbt traces replayed"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "sat-protocol" "0.6.1")
               "sat-protocol/conformance"
               "sat-protocol/spec"
               (:version "sat-backend-cdcl" "0.5.0")
               "sat-backend-cdcl/spec"
               "sat-backend-cdcl/model"
               (:version "sat-backend-dpll" "0.2.0")
               (:version "logic-protocol" "0.5.0")
               (:version "logic-backend-datalog" "0.5.0")
               "logic-backend-datalog/spec"
               "logic-backend-datalog/replay"
               (:version "spec-protocol" "0.3.0")
               (:version "spec-backend-quint" "0.2.2")
               "json-backend-jzon"
               "process-backend-uiop")
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")
               (:file "cdcl")
               (:file "sessions")
               (:file "dred")
               (:file "maps")
               (:file "quint")))
