(defsystem "harness-demos-datetime-rfc3339"
  :version "0.3.0"
  :description "Checked Gregorian dates, RFC 3339 timestamps, RFC 9557 suffixes, durations and recovery with restarts"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "datetime-protocol" "0.10.0")
               "cl-stack-tzdata")
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
