(defsystem "harness-demos-ui-model"
  :version "0.3.0"
  :description "Demo of ui-spec 0.3.0 (slice UM): the checked models of the ui-protocol run, its views, the wire and drops are emitted as Quint and checked, used as a CLOS protocol whose invariants signal, and their frozen traces are replayed on a headless ui-protocol run and over ui-wire; a trace the code does not follow is caught as SPEC-CONFORMANCE-DIVERGENCE and left with ABORT-TRACE"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "ui-spec" "0.3.0")
               (:version "ui-protocol" "0.23.0")
               "ui-protocol/headless"
               "ui-spec/headless"
               "ui-spec/wire"
               (:version "spec-backend-quint" "0.3.0")
               "process-backend-uiop"
               "json-backend-jzon")
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
