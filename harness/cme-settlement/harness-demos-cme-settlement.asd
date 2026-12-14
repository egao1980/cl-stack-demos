(defsystem "harness-demos-cme-settlement"
  :version "0.1.0"
  :description "Demo of cl-stack-calendars 0.76.0 (#147): CME sessions traded for their own trade date but not settled, next to Globex holiday halts, per product group"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "cl-stack-calendars" "0.76.0"))
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
