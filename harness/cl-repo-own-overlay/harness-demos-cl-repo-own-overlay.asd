(defsystem "harness-demos-cl-repo-own-overlay"
  :version "0.1.0"
  :description "cl-repo 0.35.0: a clean clone of a native system gets its own published natives on sync and test (cl-repository#506), with --no-own-overlay, files that stay the checkout's, an unpublished version (warning own-overlay-unavailable) and the Lisp API with its MUFFLE-WARNING restart"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "process-protocol" "0.4.1")
               (:version "process-backend-uiop" "0.3.4")
               "cl-repository-client")
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
