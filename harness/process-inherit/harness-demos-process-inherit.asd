(defsystem "harness-demos-process-inherit"
  :version "0.1.0"
  :description "Inherited stdio: process-protocol :inherit over process-backend-uiop"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "process-protocol" "0.17.0")
               (:version "process-backend-uiop" "0.7.0"))
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
