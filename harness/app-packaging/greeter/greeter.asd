;;;; The application the demo packages. A system of its own, in a directory of its
;;;; own, so that `cl-repo bundle' builds it without the packaging code.

(defsystem "greeter"
  :version "1.0.0"
  :description "A tiny command-line program that finds a resource file wherever it is installed"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "cl-stack-cli" "0.1.0")
               (:version "cl-stack-pathlib" "0.30.1")
               "app-package-protocol/runtime")
  :entry-point "greeter:main"
  :components ((:file "greeter")))
