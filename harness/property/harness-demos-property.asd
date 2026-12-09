(defsystem "harness-demos-property"
  :version "0.1.0"
  :description "Demo of rove 0.12.1's rove/property (egao1980/rove#9, cl-stack#589): every generator and combinator sampled with a seed, properties that hold, real bugs (a run-length decoder, a sorted merge) shrunk to their minimal counterexamples, seed replay, errors and Rove assertions as failures, :deadline and :max-shrinks, GEN-SUCH-THAT exhaustion with the SKIP-EXAMPLE restart and PROPERTY-UNSATISFIABLE, FOR-ALL and DEFPROPERTY in a Rove suite with Rove's report, and every minimum checked against Python Hypothesis"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "rove" "0.12.1")
               "rove/property"
               (:version "process-protocol" "0.4.1")
               (:version "process-backend-uiop" "0.3.4"))
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "code")
               (:file "suite")
               (:file "demo")))
