(defsystem "harness-demos-signals-lisps"
  :version "0.1.0"
  :description "Demo of process-protocol 0.7.0 signals on SBCL, ECL, CCL and ABCL (process-protocol#18): signal numbers, signals-supported-p, a caught raise-signal, :ignore, the signals each Lisp keeps refused with process-signal-error, and an unknown name fixed with the use-value restart"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "process-protocol" "0.7.0"))
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
