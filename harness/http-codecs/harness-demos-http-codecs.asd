(asdf:defsystem "harness-demos-http-codecs"
  :version "0.1.0"
  :description "Register an HTTP body codec and override it temporarily"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ((:version "http-protocol" "0.9.0")
               "encoding-protocol")
  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "demo")))
