(defsystem "harness-demos-ui-tui"
  :version "0.5.0"
  :description "Demo of ui-backend-tui 0.8.2 (ui-protocol in a terminal, drawn in cells through tui-protocol): every gallery program with its text capture and a headless twin, keys and an agent driving one run, a loop on the in-memory terminal, a node with no terminal form and a rejected key rule with their restarts, a file desk of the wider vocabulary worked from the keyboard, an agent that edits a text field beside a person, a layout by constraints that changes with the width, two terminals on one run, approvals of what an agent asks for, and emoji of several code points in a field"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "ui-backend-tui" "0.8.2")
               "ui-backend-tui/layout"
               (:version "ui-wire" "0.10.0")
               "ui-wire/ws"
               "ui-backend-tui/wire"
               (:version "ui-layout" "0.4.0")
               (:version "ui-protocol" "0.29.0")
               (:version "tui-protocol" "0.12.0")
               (:version "tui-backend-terminal" "0.2.0")
               (:version "tui-backend-tty" "0.2.1")
               (:version "terminal-backend-lisp" "0.2.2")
               (:version "logic-protocol" "0.8.1")
               (:version "log-protocol" "0.1.4")
               "ui-protocol/headless"
               "ui-protocol/gallery"
               "ui-protocol/commands"
               (:version "command-protocol" "0.1.2")
               (:version "policy-protocol" "0.6.1")
               "bordeaux-threads")
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")
               (:file "files")
               (:file "pair")
               (:file "widths")
               (:file "two")
               (:file "approval")))

;;; The recorder: the file desk filmed from the backend's cells. Kept apart so that the
;;; demo needs no browser and no ffmpeg.
(defsystem "harness-demos-ui-tui/record"
  :version "0.5.0"
  :description "Films five programs of the demo from the cells of the terminal backend."
  :license "MIT"
  :depends-on ("harness-demos-ui-tui"
               (:version "terminal-protocol" "0.2.0")
               ;; before the browser client, whose cl+ssl then finds OpenSSL on Windows
               "cl-stack-ssl"
               (:version "browser-protocol" "0.4.4")
               "browser-protocol/launch"
               "browser-protocol/record"
               (:version "process-protocol" "0.8.0")
               (:version "process-backend-uiop" "0.7.1")
               (:version "html-protocol" "0.1.0"))
  :pathname "src"
  :components ((:file "record")))
