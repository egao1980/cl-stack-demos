(defsystem "harness-demos-runtime"
  :version "0.2.0"
  :description "Locate SBCL's bundled systems, start a clean copy of the running Lisp, and name the runtime from a saved executable"
  :license "MIT"
  :depends-on ((:version "process-protocol" "0.16.0") "process-backend-uiop")
  :components ((:file "demo")))
