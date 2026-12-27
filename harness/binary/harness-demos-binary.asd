(defsystem "harness-demos-binary"
  :version "0.1.0"
  :description "24-bit integers, variable-length quantities and IEEE float bits, in MIDI, PCM, CBOR and Avro"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "binary-protocol" "0.3.0")
               (:version "cbor-protocol" "0.2.1")
               (:version "avro-protocol" "0.3.2"))
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
