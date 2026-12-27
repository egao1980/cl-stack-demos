(defsystem "harness-demos-secrets"
  :version "0.2.0"
  :description "Tokens that stay out of the output, and two-factor login with one-time passwords"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "secrets-protocol" "0.5.0") "secrets-protocol/store"
               "secrets-protocol/otp")
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")
               (:file "otp")))
