(defsystem "harness-demos-tui-loop"
  :version "0.1.0"
  :description "Demo of tui-protocol 0.5.0 to 0.8.0: tables with footers, ratios and styles, tqdm's bar_format, TUI-END, and a program on a real pty that lends its terminal to a child process"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "tui-protocol" "0.8.0")
               (:version "tui-protocol/widgets" "0.8.0")
               (:version "tui-backend-tty" "0.1.1")
               (:version "tui-backend-terminal" "0.1.0")
               (:version "terminal-protocol" "0.2.0")
               (:version "terminal-backend-lisp" "0.2.2")
               (:version "pty-protocol" "0.1.0")
               (:version "pty-backend-native" "0.2.1")
               (:version "process-protocol" "0.18.0")
               (:version "process-backend-uiop" "0.8.0"))
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "desk")
               (:file "demo")))

;;; The recorder, apart so that the demo needs no browser and no ffmpeg.
(defsystem "harness-demos-tui-loop/record"
  :version "0.1.0"
  :description "Films the pty session of the tui-loop demo."
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ("harness-demos-tui-loop"
               (:version "browser-protocol" "0.4.4")
               "browser-protocol/launch"
               "browser-protocol/record"
               (:version "html-protocol" "0.1.0"))
  :pathname "src"
  :components ((:file "record")))
