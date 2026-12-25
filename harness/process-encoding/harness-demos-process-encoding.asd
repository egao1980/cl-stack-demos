(defsystem "harness-demos-process-encoding"
  :version "0.1.0"
  :description "Text pipe encoding from the locale: process-protocol default-external-format over locale-protocol"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "process-protocol" "0.17.0")
               (:version "process-backend-uiop" "0.6.0")
               (:version "locale-protocol" "0.2.0"))
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
