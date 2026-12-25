(defsystem "harness-demos-ui-debugger"
  :version "0.1.0"
  :description "Demo of ui-protocol 0.9.0 (slice UT) on the headless backend: UI-INSPECT and its snapshot, the tool window of MAKE-DEBUGGER read and driven by an agent, UI-WHY for a fact of the program's rules, an error in UI-UPDATE held as a stop and answered by a restart, UI-VIEW-RESULTS and UI-ACT-LOG, a refused attach and a refused restart, and the gallery tools :debugger and :restarts"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "ui-protocol" "0.9.0")
               "ui-protocol/headless"
               "ui-protocol/debugger"
               "ui-protocol/gallery"
               "logic-protocol"
               "policy-protocol"
               "log-protocol")
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
