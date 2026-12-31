;;; The only dependency is the facade: process, environment, logging, config,
;;; arguments and paths come with it, each with its backend.
(defsystem "harness-demos-cli-facade"
  :version "0.1.0"
  :description "Demo of cl-stack-cli 0.1.0: a command-line program whose only dependency is the facade"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "cl-stack-cli" "0.1.0"))
  :pathname "src"
  :serial t
  :components ((:file "counter")
               (:file "demo")))
