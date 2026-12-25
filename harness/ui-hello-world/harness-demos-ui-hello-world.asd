(defsystem "harness-demos-ui-hello-world"
  :version "0.1.0"
  :description "The smallest UI program that runs on every backend: a greeter whose decisions and layout are Datalog rules."
  :license "MIT"
  :depends-on ((:version "ui-protocol" "0.9.0")
               "ui-protocol/headless"
               (:version "ui-backend-tui" "0.1.0")
               (:version "ui-backend-webview" "0.1.0")
               (:version "ui-backend-iup" "0.1.1")
               (:version "canvas-protocol" "0.9.1")
               (:version "logic-protocol" "0.9.0")
               (:version "logic-backend-datalog" "0.8.1")
               (:version "log-protocol" "0.1.4")
               "bordeaux-threads")
  :pathname "src"
  :components ((:file "package")
               (:file "hello")
               (:file "backends")
               (:file "main")))

;;; The recorder: films of the tour's script. Kept apart so that the greeter
;;; itself needs no browser, no ffmpeg and none of the systems below.
(defsystem "harness-demos-ui-hello-world/record"
  :version "0.1.0"
  :description "Films the hello-world script on the terminal, web page and native backends."
  :license "MIT"
  :depends-on ("harness-demos-ui-hello-world"
               (:version "cl-stack-iup" "4.0.0.2")
               (:version "browser-protocol" "0.4.4")
               "browser-protocol/launch"
               "browser-protocol/record"
               (:version "process-protocol" "0.8.0")
               (:version "process-backend-uiop" "0.7.1")
               (:version "html-protocol" "0.1.0")
               "cffi")
  :pathname "src"
  :components ((:file "record")))
