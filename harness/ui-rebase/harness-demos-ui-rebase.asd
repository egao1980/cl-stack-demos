(defsystem "harness-demos-ui-rebase"
  :version "0.1.0"
  :description "Demo of ui-protocol 0.5.0 (slice UR) on the headless backend: the run's fact base read with UI-FACTS and UI-QUERY, changes attributed to principals, a queued event refused as stale and explained with UI-EXPLAIN, :saw, a :rebase stale rule with UI-REFUSE, UI-CHANGES-SINCE for an agent, UI-STALE-CHANGE recovered with USE-CURRENT and REBASE, and UI-UNKNOWN-VIEW with USE-VALUE"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "ui-protocol" "0.5.0")
               "ui-protocol/headless"
               "policy-protocol"
               "log-protocol")
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
