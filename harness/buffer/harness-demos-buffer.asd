(defsystem "harness-demos-buffer"
  :version "0.1.0"
  :description "Write and read a length-prefixed binary payload in memory"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "buffer-protocol" "0.4.0"))
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
