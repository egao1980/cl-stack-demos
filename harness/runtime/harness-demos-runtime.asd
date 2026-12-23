(defsystem "harness-demos-runtime"
  :version "0.1.0"
  :description "Locate SBCL's bundled systems and start a clean copy of the running Lisp"
  :license "MIT"
  :depends-on ((:version "process-protocol" "0.14.0") "process-backend-uiop")
  :components ((:file "demo")))
