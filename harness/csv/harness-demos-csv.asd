(defsystem "harness-demos-csv"
  :version "0.1.0"
  :description "Round-trip CSV values and distinguish blank lines from empty fields"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "csv-protocol" "0.3.0")
               (:version "serdes-protocol" "0.5.0"))
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
