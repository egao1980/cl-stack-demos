(defsystem "harness-demos-encoding"
  :version "0.4.0"
  :description "CP437 ZIP names, Base64 line endings, LEB128 varints and a Latin-1 text stream"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "encoding-protocol" "0.19.0") "encoding-protocol/text-stream")
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "text-stream")
               (:file "demo")))
