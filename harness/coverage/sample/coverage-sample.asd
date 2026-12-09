(defsystem "coverage-sample"
  :version "0.1.0"
  :description "A tiny library for the cl-repo test --coverage demo: one well-tested function, one with a branch the tests never take, one with no test."
  :author "Nikolai Matiushev"
  :license "MIT"
  :pathname "src"
  :components ((:file "grades"))
  :in-order-to ((test-op (test-op "coverage-sample/tests"))))

(defsystem "coverage-sample/tests"
  :depends-on ("coverage-sample"
               (:version "rove" "0.12.2"))
  :pathname "tests"
  :components ((:file "grades-test"))
  :perform (test-op (o c)
             (unless (symbol-call :rove :run c)
               (error "tests failed for ~A" (component-name c)))))
