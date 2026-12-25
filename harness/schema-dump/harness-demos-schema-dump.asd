(defsystem "harness-demos-schema-dump"
  :version "0.1.0"
  :description "Demo of schema-protocol 0.4.1 dump: (list X) slots as JSON arrays, NIL as [], DUMP-FIELD methods for wire names, parse of dump output, and a validation error with its use-value restart"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "schema-protocol" "0.4.1")
               (:version "json-protocol" "0.18.0")
               (:version "json-backend-jzon" "0.12.0"))
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
