(defsystem "harness-demos-encoding"
  :version "0.6.0"
  :description "CP437 ZIP names, Base64 line endings, LEB128 varints, Latin-1 and multi-octet text streams and buffers cut mid-character"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "encoding-protocol" "0.21.0") "encoding-protocol/text-stream")
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "text-stream")
               (:file "multibyte-stream")
               (:file "cut-buffer")
               (:file "demo")))
