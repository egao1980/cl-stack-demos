(defsystem "harness-demos-icu-calls"
  :version "0.1.0"
  :description "Demo of cl-stack-icu 79.1.4: non-ASCII MF2 messages, the exported call helpers (with-uchars, call-with-uchar-output, with-icu-error), ICU-ERROR, and UIDNAInfo error bits named by the uidna-error cenum"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "cl-stack-icu" "79.1.4"))
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
