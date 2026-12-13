(defsystem "harness-demos-sexp-safe-read"
  :version "0.1.0"
  :description "Demo of sexp-protocol 0.4.0 (serdes-protocol#10): SAFE-READ-SEXP on untrusted settings text, no interning, no evaluation, refusals as SEXP-UNSAFE-SYNTAX with USE-VALUE, the :SAFE backend through SERDES-PROTOCOL:DECODE"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "serdes-protocol" "0.4.0")
               (:version "sexp-protocol" "0.4.0"))
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
