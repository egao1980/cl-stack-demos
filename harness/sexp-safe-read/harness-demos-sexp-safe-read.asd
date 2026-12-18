(defsystem "harness-demos-sexp-safe-read"
  :version "0.3.0"
  :description "Safe S-expression messages and settings, reader limits and policy decisions"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "serdes-protocol" "0.4.0")
               (:version "sexp-protocol" "0.9.0")
               (:version "policy-protocol" "0.6.0")
               (:version "logic-backend-datalog" "0.6.0"))
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
