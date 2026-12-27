(defsystem "harness-demos-ui-model"
  :version "0.2.0"
  :description "Demo of ui-spec 0.1.1 (slice UM): the checked model of the ui-protocol run, views and outbox is emitted as Quint and checked, used as a CLOS protocol whose invariants signal, and its frozen traces are replayed on a headless ui-protocol run; a trace ui-protocol does not follow is caught as SPEC-CONFORMANCE-DIVERGENCE and left with ABORT-TRACE"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "ui-spec" "0.2.0")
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
