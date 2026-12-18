(defsystem "harness-demos-secrets"
  :version "0.1.0"
  :description "Generate and check tokens without exposing their contents"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "secrets-protocol" "0.3.0"))
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
