(defsystem "harness-demos-cl-idna"
  :version "0.1.0"
  :description "Demo of cl-idna 0.2.0: UTS #46 rev 33 on Unicode 18.0.0 tables (STD3 as a check, RFC 3492 Punycode, multi-code-point mappings, CONTEXTJ with Joining_Type), IDNA-ERROR status codes with CONTINUE / USE-VALUE, and quri host encoding on top"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "cl-idna" "0.2.0") (:version "quri" "0.8.0") "babel")
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
