(defsystem "harness-demos-ui-commands"
  :version "0.1.0"
  :description "Demo of ui-protocol/commands 0.27.0 in the terminal backend: a palette worked from the keyboard, forms for missing and secret arguments, commands that follow a rule, and an agent that runs a command and has to ask for one"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "ui-protocol" "0.29.0")
               "ui-protocol/commands"
               (:version "command-protocol" "0.1.2")
               (:version "policy-protocol" "0.6.1")
               (:version "ui-backend-tui" "0.7.0")
               (:version "tui-protocol" "0.9.0")
               (:version "log-protocol" "0.3.0")
               "bordeaux-threads")
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "notes")
               (:file "script")
               (:file "filling")
               (:file "demo")))

;;; The recorder: the script filmed from the backend's cells. Kept apart so that the demo
;;; needs no browser and no ffmpeg.
(defsystem "harness-demos-ui-commands/record"
  :version "0.1.0"
  :description "Films the script of the demo from the cells of the terminal backend."
  :license "MIT"
  :depends-on ("harness-demos-ui-commands"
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
