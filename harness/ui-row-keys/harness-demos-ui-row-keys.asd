(defsystem "harness-demos-ui-row-keys"
  :version "0.1.0"
  :description "Demo of ui-protocol 0.21.0: a table whose rows are named by :ROW-KEY next to one that names them by index, and a headless run that outlives its thread"
  :license "MIT"
  :depends-on ((:version "ui-protocol" "0.21.0")
               "ui-protocol/headless"
               (:version "canvas-protocol" "0.9.1")
               "bordeaux-threads")
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))

;;; The recorder: the same script on a virtual terminal, filmed. Kept apart so that the
;;; demo needs no browser and no ffmpeg.
(defsystem "harness-demos-ui-row-keys/record"
  :version "0.1.0"
  :description "Films the row-key demo on the terminal backend."
  :license "MIT"
  :depends-on ("harness-demos-ui-row-keys"
               (:version "ui-backend-tui" "0.1.0")
               (:version "browser-protocol" "0.4.4")
               "browser-protocol/launch"
               "browser-protocol/record"
               (:version "process-protocol" "0.8.0")
               (:version "process-backend-uiop" "0.7.1")
               (:version "html-protocol" "0.1.0"))
  :pathname "src"
  :components ((:file "record")))
