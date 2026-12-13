(defsystem "harness-demos-datetime-rfc3339"
  :version "0.1.0"
  :description "Demo of datetime-protocol 0.7.0: strict RFC 3339 date-times, RFC 9557 zone and tag suffixes, the unknown-zone restart, full-time with leap seconds, ISO 8601 / RFC 3339 durations across a DST change, and the JSON-Schema-Test-Suite format cases"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "datetime-protocol" "0.7.0")
               "cl-stack-tzdata")
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
