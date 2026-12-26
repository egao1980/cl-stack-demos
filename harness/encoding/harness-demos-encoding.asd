(defsystem "harness-demos-encoding"
  :version "0.8.0"
  :description "CP437 ZIP names, Base64 line endings, LEB128 varints, Latin-1, multi-octet and UTF-16 / UTF-32 BOM text streams, buffers cut mid-character, locale defaults and replacement characters"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "encoding-protocol" "0.24.0") "encoding-protocol/text-stream"
               (:version "locale-protocol" "0.2.0"))
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "text-stream")
               (:file "multibyte-stream")
               (:file "cut-buffer")
               (:file "bom-stream")
               (:file "locale-replace")
               (:file "demo")))
