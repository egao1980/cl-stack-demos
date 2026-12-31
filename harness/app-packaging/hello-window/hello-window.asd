;;;; The windowed application the UI part packages. As ../greeter/, a system of its own
;;;; that `cl-repo bundle' builds without the packaging code.

(defsystem "hello-window"
  :version "1.0.0"
  :description "A window with a picture, a text and a button, that finds its picture wherever it is installed"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "ui-protocol" "0.29.1")
               (:version "ui-backend-webview" "0.10.1")
               "ui-backend-webview/window"
               ;; what the window modes need: the webview, and images for UI-CAPTURE
               (:version "cl-stack-webview" "0.12.0.3")
               (:version "image-protocol" "0.5.0")
               (:version "canvas-protocol" "0.22.0")
               (:version "cl-stack-cli" "0.1.0")
               (:version "cl-stack-pathlib" "0.30.1")
               "app-package-protocol/runtime")
  :entry-point "hello-window:main"
  :components ((:file "hello-window")))
