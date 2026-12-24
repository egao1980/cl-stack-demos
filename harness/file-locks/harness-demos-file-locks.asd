(defsystem "harness-demos-file-locks"
  :version "0.1.0"
  :description "File locks and memory-mapped files with cl-stack-pathlib 0.25.0"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "cl-stack-pathlib" "0.25.0")
               (:version "buffer-protocol" "0.4.0")
               (:version "process-protocol" "0.14.0")
               (:version "process-backend-uiop" "0.6.0"))
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
