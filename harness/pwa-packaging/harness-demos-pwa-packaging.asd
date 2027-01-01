(defsystem "harness-demos-pwa-packaging"
  :version "0.1.0"
  :description "Demo of app-package-backend-pwa 0.1.0: the departures board of ../web-worker-pwa/ built with cl-repo bundle for the browser, described once, and staged as an installable web application that starts offline"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "app-package-protocol" "0.3.0")
               (:version "app-package-protocol/bundle" "0.3.0")
               (:version "app-package-backend-pwa" "0.1.0")
               ;; the codecs, the HTML parser and the process backend are the application's
               ;; choice
               (:version "compression-protocol" "0.18.0")
               (:version "compression-backend-chipz" "0.7.0")
               (:version "image-backend-lisp" "0.2.0")
               (:version "html-backend-plump" "0.2.0")
               (:version "process-backend-uiop" "0.10.0"))
  :pathname "src"
  :serial t
  :components ((:file "package")
               (:file "demo")))
