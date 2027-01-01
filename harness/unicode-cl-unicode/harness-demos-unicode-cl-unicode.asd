(defsystem "harness-demos-unicode-cl-unicode"
  :version "0.4.0"
  :description "Demo of unicode-backend-cl-unicode 0.8.0 on cl-unicode 0.3.6 (Unicode 18.0.0): new characters, emoji properties, full case mapping with Final_Sigma, titlecase with WB3c, UTS #46 STD3 rules; UNICODE-IDNA-ERROR and a retry restart; names derived by rule, normalization quick check, packed property tables; POSIX blank; XID properties as ICU; IDNA by cl-idna 0.2.0 (Punycode, Bidi, CONTEXTJ, DNS length, CONTINUE); grapheme clusters and words (UAX #29)"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "unicode-backend-cl-unicode" "0.8.0")
               (:version "cl-unicode" "0.3.6"))
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
