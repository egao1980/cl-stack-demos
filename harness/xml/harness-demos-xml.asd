(defsystem "harness-demos-xml"
  :version "0.2.0"
  :description "Write a doctype; read a document without fetching its external DTD"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "xml-protocol" "0.9.0")
               (:version "xml-backend-native" "0.9.0"))
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
