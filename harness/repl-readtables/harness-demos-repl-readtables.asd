(defsystem "harness-demos-repl-readtables"
  :version "0.1.0"
  :description "Demo of repl-protocol 0.15.0 (repl-protocol#79): compile a form in a live image with its file's own readtable, on Slynk and Swank"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "repl-protocol" "0.15.0")
               "repl-backend-slynk"
               "repl-backend-swank"
               "process-backend-uiop")
  ;; repl-spawn images load the servers with ASDF from where this image finds them
  :properties (:cl-repo (:ci (:with ("slynk" "swank"))))
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
