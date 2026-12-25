(defsystem "harness-demos-a2a-wire"
  :version "0.1.0"
  :description "Demo of a2a-protocol 0.8.0 wire types: three part classes, a generic ENCODE-PART, data parts whose value is false or null, legacy field names, and the one-kind-per-part check with its condition and USE-VALUE restart"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "a2a-protocol" "0.8.0") (:version "schema-protocol" "0.3.6"))
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
