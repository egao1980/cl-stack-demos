(defsystem "harness-demos-xml"
  :version "0.1.0"
  :description "Read a document without fetching its external DTD"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "xml-protocol" "0.8.0")
               (:version "xml-backend-native" "0.8.0"))
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
