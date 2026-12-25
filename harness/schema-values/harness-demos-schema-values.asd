(defsystem "harness-demos-schema-values"
  :version "0.1.0"
  :description "Demo of schema-protocol 0.6.0 validate-value / value-valid-p: one value checked against a bare type with slot options (bounds, lengths, pattern, format, coercion, sequences, a nested schema), issue paths relative to the value, an unknown type, and the use-value restart"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "schema-protocol" "0.6.0"))
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
