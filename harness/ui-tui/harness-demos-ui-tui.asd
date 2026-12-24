(defsystem "harness-demos-ui-tui"
  :version "0.1.0"
  :description "Demo of ui-backend-tui 0.1.0 (ui-protocol in a terminal, drawn in cells through tui-protocol): every gallery program with its text capture and a headless twin, keys and an agent driving one run, a loop on the in-memory terminal, a node with no terminal form and a rejected key rule with their restarts"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "ui-backend-tui" "0.1.0")
               (:version "ui-protocol" "0.5.0")
               (:version "tui-protocol" "0.4.0")
               (:version "tui-backend-terminal" "0.1.0")
               (:version "terminal-backend-lisp" "0.2.2")
               (:version "logic-protocol" "0.8.1")
               (:version "log-protocol" "0.1.4")
               "ui-protocol/headless"
               "ui-protocol/gallery"
               "bordeaux-threads")
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
