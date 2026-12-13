(defsystem "harness-demos-mail-addr-spec"
  :version "0.1.0"
  :description "Demo of mail-protocol 0.5.0 PARSE-ADDR-SPEC / VALID-ADDR-SPEC-P: strict RFC 5321 Mailbox check (RFC 6531 with :idn), domains through cl-stack-idna 0.2.0, address literals through ip-protocol, MAIL-ADDRESS-ERROR with its cause and the USE-VALUE restart"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "mail-protocol" "0.5.0")
               (:version "cl-stack-idna" "0.2.0")
               (:version "ip-protocol" "0.2.0"))
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
