(defsystem "harness-demos-schema-union"
  :version "0.1.0"
  :description "Demo of checks that belong to a tagged union: JSON Schema keywords beside oneOf + discriminator, and VALIDATE-OBJECT-AS methods"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "schema-protocol" "0.10.0")
               (:version "schema-protocol-json" "0.8.7")
               (:version "json-protocol" "0.22.0"))
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
