(defsystem "harness-demos-idna"
  :version "0.2.0"
  :description "Demo of cl-stack-idna 0.5.0: UTS #46 ToASCII / ToUnicode like ICU (mapping, A-labels decoded and checked, CheckHyphens, CheckBidi, CheckJoiners, VerifyDnsLength, opt-in CONTEXTO and strict IDNA2008), IDNA-ERROR codes, and the CONTINUE / USE-VALUE restarts"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "cl-stack-idna" "0.5.0"))
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
