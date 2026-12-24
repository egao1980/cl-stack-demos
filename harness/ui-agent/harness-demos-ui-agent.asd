(defsystem "harness-demos-ui-agent"
  :version "0.1.0"
  :description "Demo of ui-protocol 0.3.0 agent access (slice UA) on the headless backend: an agent lists runs, reads the tree, fills and submits a form by key path, answers a dialog, a file chooser and an alert, recovers from UI-NOT-ACTIONABLE with USE-VALUE, is held by a policy-protocol policy (permit / ask / forbid) with the log lines, waits on the virtual clock and watches commits"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "ui-protocol" "0.3.0")
               "ui-protocol/headless"
               "ui-protocol/gallery"
               (:version "policy-protocol" "0.6.1")
               (:version "log-protocol" "0.1.4")
               "bordeaux-threads")
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
