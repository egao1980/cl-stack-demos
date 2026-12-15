(defsystem "harness-demos-unicode-cl-unicode"
  :version "0.2.1"
  :description "Demo of unicode-backend-cl-unicode 0.2.5 on cl-unicode 0.3.1 (Unicode 18.0.0): new characters, emoji properties, full case mapping with Final_Sigma, titlecase with WB3c, UTS #46 STD3 rules; UNICODE-IDNA-ERROR and a retry restart; names derived by rule, normalization quick check, packed property tables; POSIX blank; XID properties as ICU"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "unicode-backend-cl-unicode" "0.2.5")
               (:version "cl-unicode" "0.3.1"))
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
