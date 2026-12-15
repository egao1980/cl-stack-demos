(defsystem "harness-demos-unicode-cl-unicode"
  :version "0.1.0"
  :description "Demo of unicode-backend-cl-unicode 0.2.1 on cl-unicode 0.2.0 (Unicode 18.0.0): new characters, emoji properties, full case mapping with Final_Sigma, titlecase with WB3c, UTS #46 STD3 rules; UNICODE-IDNA-ERROR and a retry restart"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "unicode-backend-cl-unicode" "0.2.1")
               (:version "cl-unicode" "0.2.0"))
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
