(defsystem "harness-image-setup"
  :description "A plain child SBCL started from cl-repo test loads CL_REPO_IMAGE_SETUP and gets the image's systems and fasls (cl-repository#527)"
  :version "0.1.0"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ("alexandria"
               (:version "process-protocol" "0.14.0")
               "process-backend-uiop")
  :components ((:file "demo"))
  :perform (test-op (operation system)
             (declare (ignore operation system))
             (uiop:symbol-call :harness-image-setup :run-demo)))
