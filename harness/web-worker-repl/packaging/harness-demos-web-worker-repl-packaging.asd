(defsystem "harness-demos-web-worker-repl-packaging"
  :version "0.1.0"
  :description "Builds the world of ../ with cl-repo bundle and packages it as an installable web application"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "app-package-protocol" "0.3.0")
               "app-package-protocol/bundle"
               (:version "app-package-backend-pwa" "0.2.0")
               ;; codecs and the HTML parser of the checks: the application's choice
               (:version "compression-protocol" "0.18.0")
               (:version "compression-backend-chipz" "0.7.0")
               (:version "image-backend-lisp" "0.2.0")
               (:version "html-backend-plump" "0.2.0")
               (:version "process-backend-uiop" "0.10.0"))
  :components ((:file "packaging")))
