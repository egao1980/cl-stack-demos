(defsystem "harness-demos-coverage"
  :version "0.1.0"
  :description "Demo of cl-repo test --coverage (cl-repo client 0.28.0, cl-repository#320) on a tiny sample library with a Rove test system: the per-file and total expression / branch / line table, --coverage-min failing with exit 1, --coverage-html and --coverage-lcov, COVERAGE-BELOW-MINIMUM with CONTINUE through the client's own cl-repository-client/coverage, and coverage.py on the same module in Python as the cross-check"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "process-protocol" "0.4.2")
               (:version "process-backend-uiop" "0.3.5"))
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
