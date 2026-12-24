(defsystem "harness-demos-ui-offline"
  :version "0.1.0"
  :description "Demo of ui-protocol 0.4.0 (slice UD) on the headless backend: a view of a run goes away and comes back, its outbox is delivered by event id with a result per event, it resyncs by commit number, a view that stays away past the timeout is given up on and its pending request is cancelled, and UI-UNKNOWN-VIEW is recovered with USE-VALUE"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "ui-protocol" "0.4.0")
               "ui-protocol/headless")
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
