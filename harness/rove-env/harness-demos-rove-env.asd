;;; cl-stack-rove is loaded by the demo, after it showed Rove without it.
(defsystem "harness-demos-rove-env"
  :version "0.1.0"
  :description "Demo of cl-stack-rove 0.1.0 and rove 0.16.0: a test run with :env, with Rove alone and with cl-stack-rove loaded"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "rove" "0.16.0") "harness-demos-rove-env/suite")
  :pathname "src"
  :components ((:file "demo")))

(defsystem "harness-demos-rove-env/suite"
  :depends-on ((:version "rove" "0.16.0"))
  :pathname "src"
  :components ((:file "suite")))

(defsystem "harness-demos-rove-env/with-cl-stack-rove"
  :depends-on ("harness-demos-rove-env" (:version "cl-stack-rove" "0.1.0")))
