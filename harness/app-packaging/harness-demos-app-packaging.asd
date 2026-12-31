(defsystem "harness-demos-app-packaging"
  :version "0.1.0"
  :description "Demo of app-package-protocol 0.2.0 and its .deb, macOS and Windows backends: one command-line application, built with cl-repo bundle, described once and packaged for three targets; a program with a window, started from its Windows package with no console"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "app-package-protocol" "0.2.0")
               "app-package-protocol/bundle"
               (:version "app-package-backend-deb" "0.1.0")
               (:version "app-package-backend-macos" "0.1.0")
               (:version "app-package-backend-windows" "0.2.0")
               ;; the codecs and the process backend are the application's choice
               (:version "compression-protocol" "0.18.0")
               (:version "compression-backend-chipz" "0.7.0")
               (:version "image-protocol" "0.5.0")
               (:version "image-backend-lisp" "0.2.0")
               (:version "xml-backend-native" "0.9.0")
               (:version "process-protocol" "0.20.0")
               (:version "process-backend-uiop" "0.10.0")
               (:version "cl-stack-pathlib" "0.30.1"))
  :pathname "src"
  :serial t
  :components ((:file "package")
               (:file "report")
               (:file "demo")
               (:file "window")))
