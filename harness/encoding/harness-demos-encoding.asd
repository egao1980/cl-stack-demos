(defsystem "harness-demos-encoding"
  :version "0.5.0"
  :description "CP437 ZIP names, Base64 line endings, LEB128 varints, a Latin-1 text stream and buffers cut mid-character"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "encoding-protocol" "0.20.0") "encoding-protocol/text-stream")
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "text-stream")
               (:file "cut-buffer")
               (:file "demo")))
