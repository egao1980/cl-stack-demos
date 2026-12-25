(defsystem "harness-demos-schema-runtime"
  :version "0.1.0"
  :description "Demo of schema-protocol 0.7.0 run-time schemas: make-schema from data (named and anonymous, no functions defined, locked slot names), defschema (:accessors nil), remove-schema, and schema-type-warning for an unknown slot type with muffle-warning"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "schema-protocol" "0.7.0"))
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
