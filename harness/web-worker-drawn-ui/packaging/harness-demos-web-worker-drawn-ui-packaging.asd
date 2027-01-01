(defsystem "harness-demos-web-worker-drawn-ui-packaging"
  :version "0.1.0"
  :description "Packages the world of ../ as an installable web application that starts offline"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "app-package-protocol" "0.3.0")
               (:version "app-package-backend-pwa" "0.3.0")
               ;; codecs and the HTML parser of the checks: the application's choice
               (:version "compression-protocol" "0.18.0")
               (:version "compression-backend-chipz" "0.7.0")
               (:version "image-backend-lisp" "0.2.0")
               (:version "html-backend-plump" "0.2.0"))
  :components ((:file "packaging")))
