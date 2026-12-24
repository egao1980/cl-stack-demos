(defsystem "harness-demos-ui-collections"
  :version "0.1.0"
  :description "Demo of ui-protocol 0.6.0 (slice UL) on the headless backend: a catalogue of 10000 items shown through a COLLECTION window of 20, :range requests, UI-ROW and the :outside-window refusal with UI-ERROR-COLLECTION, CHOOSE decided by a logic-protocol view rule over a width fact, a run-keyed search field that moves between layouts and keeps its handle, restoration records and UI-HAND-OFF between two views, the cost of a commit against a stack of every row, and the records UI-ACT logs"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "ui-protocol" "0.6.0")
               "ui-protocol/headless"
               "logic-protocol"
               "log-protocol")
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
