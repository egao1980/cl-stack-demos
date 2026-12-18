(defsystem "harness-demos-encoding"
  :version "0.1.0"
  :description "Round-trip a legacy ZIP entry name through code page 437"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "encoding-protocol" "0.14.0"))
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
