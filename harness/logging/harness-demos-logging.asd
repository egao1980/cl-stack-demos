(defsystem "harness-demos-logging"
  :version "0.1.0"
  :description "Library log lines under the library's name, and secrets masked before any sink"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "log-protocol" "0.3.0") "sexp-protocol")
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "library")
               (:file "demo")))
