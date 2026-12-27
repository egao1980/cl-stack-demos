(defsystem "harness-demos-ui-rebase"
  :version "0.2.0"
  :description "Demo of ui-protocol (slice UR, and the read-only rule of 0.18.0) on the headless backend: the run's fact base read with UI-FACTS and UI-QUERY, changes attributed to principals, a queued event refused as stale and explained with UI-EXPLAIN, :saw, a :rebase stale rule with UI-REFUSE, UI-CHANGES-SINCE for an agent, UI-STALE-CHANGE recovered with USE-CURRENT and REBASE, UI-UNKNOWN-VIEW with USE-VALUE, and a read-only field that the program changes and a person does not"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "ui-protocol" "0.18.0")
               "ui-protocol/headless"
               "policy-protocol"
               "log-protocol")
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
