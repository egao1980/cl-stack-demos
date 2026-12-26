(defsystem "harness-demos-binary"
  :version "0.1.0"
  :description "24-bit integers and variable-length quantities in a MIDI track and PCM samples"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "binary-protocol" "0.2.0"))
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
