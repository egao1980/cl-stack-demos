(defsystem "harness-demos-micro-live"
  :version "0.1.0"
  :description "Two views of a live Micro coding session"
  :license "MIT"
  :depends-on ((:version "cl-stack-micro" "0.14.0")
               "cl-stack-micro/ui"
               (:version "ui-protocol" "0.29.0")
               (:version "ui-layout" "0.7.1")
               (:version "ui-backend-webview" "0.10.1")
               "ui-backend-webview/layout"
               (:version "ui-backend-tui" "0.8.2")
               "ui-backend-tui/layout" "ui-backend-tui/wire"
               (:version "ui-wire" "0.15.0")
               (:version "tui-backend-terminal" "0.3.0")
               (:version "terminal-backend-lisp" "0.2.2")
               "cl-stack-ssl"
               (:version "browser-protocol" "0.5.0")
               "browser-protocol/launch"
               "slynk")
  :components ((:file "live")))
