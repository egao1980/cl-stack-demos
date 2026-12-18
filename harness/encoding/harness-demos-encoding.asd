(defsystem "harness-demos-encoding"
  :version "0.3.0"
  :description "CP437 ZIP names, Base64 line endings and LEB128 varints"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "encoding-protocol" "0.16.0"))
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
