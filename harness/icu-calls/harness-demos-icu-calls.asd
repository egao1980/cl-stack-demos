(defsystem "harness-demos-icu-calls"
  :version "0.2.0"
  :description "Demo of cl-stack-icu 79.1.5: non-ASCII MF2 messages, the exported call helpers (with-uchars, foreign-uchars, call-with-uchar-output with a size guess, with-icu-error), ICU-ERROR, and UIDNAInfo error bits named by the uidna-error cenum"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "cl-stack-icu" "79.1.5"))
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
