(defsystem "harness-demos-schema-dump"
  :version "0.4.0"
  :description "Demo of schema-protocol 0.9.0 dump: (list X) slots as JSON arrays, NIL as [], DUMP-FIELD methods for wire names, parse of dump output, (:nil-is-absent t) for optional slots, validation errors with their use-value restart, field restarts on a type mismatch, and VALIDATE-FIELD on a whole list"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "schema-protocol" "0.9.0")
               (:version "json-protocol" "0.18.0")
               (:version "json-backend-jzon" "0.12.0"))
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
