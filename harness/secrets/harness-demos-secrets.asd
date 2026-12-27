(defsystem "harness-demos-secrets"
  :version "0.3.0"
  :description "Tokens that stay out of the output, login with one-time passwords, a key in the OS secret store"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "secrets-protocol" "0.6.0") "secrets-protocol/store"
               "secrets-protocol/otp" "secrets-protocol/os-store")
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")
               (:file "otp")
               (:file "os-store")))
