(defsystem "greeter"
  :version "1.0.0"
  :description "A window with a greeter in it, to be bundled as a Windows GUI program."
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "ui-protocol" "0.29.1")
               (:version "ui-backend-webview" "0.10.0")
               "ui-backend-webview/window"
               ;; What the window modes need: the webview with its helper program,
               ;; and images for UI-CAPTURE.
               (:version "cl-stack-webview" "0.12.0.3")
               (:version "image-protocol" "0.5.0")
               (:version "image-backend-lisp" "0.2.0")
               "bordeaux-threads")
  :pathname "src"
  :components ((:file "greeter"))
  :entry-point "greeter:main"
  ;; `cl-repo bundle` makes a program without a console window. What it prints
  ;; goes to %LOCALAPPDATA%\greeter\greeter.log when Windows gives it no output.
  :properties (:cl-repo (:bundle (:gui t :log-file "greeter.log"))))
