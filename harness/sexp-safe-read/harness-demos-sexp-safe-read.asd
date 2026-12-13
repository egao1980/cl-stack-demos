(defsystem "harness-demos-sexp-safe-read"
  :version "0.2.0"
  :description "Demo of sexp-protocol 0.5.0 (serdes-protocol#10, #20): SAFE-READ-SEXP on untrusted settings text, no interning, no evaluation, refusals as SEXP-UNSAFE-SYNTAX with USE-VALUE, the :SAFE backend through SERDES-PROTOCOL:DECODE, :UNKNOWN-SYMBOL as a function, and policy-protocol 0.6.0 LOAD-POLICY reading sexp through it"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "serdes-protocol" "0.4.0")
               (:version "sexp-protocol" "0.5.0")
               (:version "policy-protocol" "0.6.0")
               (:version "logic-backend-datalog" "0.6.0"))
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
