(defsystem "harness-demos-tui-wake"
  :version "0.1.0"
  :description "Demo of tui-backend-tty 0.2.0 and tui-backend-terminal 0.2.0: background results that show at once, the terminal's size without a backend, and native standard error kept off the screen"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "tui-protocol" "0.9.0")
               (:version "tui-backend-tty" "0.2.0")
               (:version "tui-backend-terminal" "0.3.0")
               (:version "terminal-protocol" "0.2.0")
               (:version "terminal-backend-lisp" "0.2.2")
               (:version "pty-protocol" "0.2.0")
               (:version "pty-backend-native" "0.3.0")
               (:version "process-protocol" "0.20.0")
               (:version "process-backend-uiop" "0.8.0")
               "uiop"
               "bordeaux-threads")
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "crawler")
               (:file "demo")))

(defsystem "harness-demos-tui-wake/record"
  :version "0.1.0"
  :description "Films the pty session of the tui-wake demo."
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ("harness-demos-tui-wake"
               (:version "browser-protocol" "0.4.4")
               "browser-protocol/launch"
               "browser-protocol/record"
               (:version "html-protocol" "0.1.0"))
  :pathname "src"
  :components ((:file "record")))
