(defsystem "harness-demos-fixtures"
  :version "0.1.1"
  :description "Demo of rove-fixtures 0.1.1 (cl-stack#1000): named fixtures on Rove 0.14.0's around hooks. DEFFIXTURE with YIELD, WITH-FIXTURE / WITH-FIXTURES, dependencies and reuse, teardown on error / throw, USE-FIXTURES :each and :suite on a Rove suite with a failing test whose fixtures are still torn down, a hand-written hook through CALL-WITH-FIXTURES, the conditions FIXTURE-NOT-ACTIVE, UNDEFINED-FIXTURE (USE-VALUE restarts) and FIXTURE-DID-NOT-YIELD, and teardown levels where a failing inner level still runs the outer one"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "rove" "0.14.0")
               (:version "rove-fixtures" "0.1.1"))
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "fixtures")
               (:file "suite")
               (:file "demo")))
