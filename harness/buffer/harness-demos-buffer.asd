(defsystem "harness-demos-buffer"
  :version "0.3.0"
  :description "Write and read a length-prefixed binary payload in memory, preview the start of a large file"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "buffer-protocol/octets" "0.7.0") "uiop")
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
