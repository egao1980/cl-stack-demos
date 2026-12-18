(defsystem "harness-demos-encoding"
  :version "0.2.0"
  :description "CP437 ZIP names and Base64 line endings"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "encoding-protocol" "0.15.0"))
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
