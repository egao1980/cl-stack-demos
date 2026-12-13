(defsystem "harness-demos-repl-concurrency"
  :version "0.1.0"
  :description "Demo of repl-protocol 0.11.0 (repl-protocol#60): calls from several threads on one connection. Swank and Python run them side by side, Node (CDP) takes turns; each call gets its own value and output, concurrent restarts each leave one stop, a call that cannot get its turn signals REPL-TIMEOUT with KEEP-WAITING"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "repl-protocol" "0.11.1")
               "repl-backend-swank"
               (:version "repl-backend-python" "0.4.0")
               (:version "repl-backend-cdp" "0.2.2")
               "process-backend-uiop"
               "bordeaux-threads")
  ;; repl-spawn images load swank with ASDF from where this image finds it
  :properties (:cl-repo (:ci (:with ("swank"))))
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
