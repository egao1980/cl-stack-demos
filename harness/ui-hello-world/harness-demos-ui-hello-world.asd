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
